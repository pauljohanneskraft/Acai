import AcaiCore
import AcaiTreeSitter

/// Walks a tree-sitter C or C++ AST and builds its `CodeArtifact`, sequencing collaborators that
/// each own one concern. Every collaborator is built once, in `init`.
///
/// C and C++ share one extractor because tree-sitter-cpp reuses tree-sitter-c's node types
/// (`struct_specifier`, `enum_specifier`, `function_definition`, `field_declaration`, …). The
/// `dialect` only decides which `SourceLanguage` the artifact reports; the C++-only node types
/// (`class_specifier`, `namespace_definition`, `template_declaration`, `access_specifier`,
/// `base_class_clause`) never appear in a C tree, so handling them unconditionally is safe.
struct CFamilyExtractor {

    /// C/C++ structural decision-point node types for cyclomatic complexity.
    static let branchNodeKinds: Set<String> = [
        "if_statement", "for_statement", "for_range_loop", "while_statement", "do_statement",
        "case_statement", "catch_clause"
    ]

    private static let recordSpecifierKinds: Set<String> = [
        "struct_specifier", "union_specifier", "enum_specifier", "class_specifier"
    ]

    let context: SourceFileContext
    let dialect: CFamilyDialect
    let typeReferences: CFamilyTypeReferenceResolver
    let memberExtractor: CFamilyMemberExtractor
    let assignmentSyntax: CFamilyAssignmentSyntax
    let callSites: CallSiteResolver
    let assignments: AssignmentResolver
    let fieldReads: FieldReadResolver
    /// Doxygen's four markers; a plain `//` or `/* */` comment documents nothing.
    let documentation = DocumentationReader(
        convention: DocumentationComment(
            linePrefixes: ["///", "//!"], blockOpenings: ["/**", "/*!"], blockClosing: "*/", continuationMarker: "*"
        ),
        transparentParentTypes: ["declaration", "field_declaration", "type_definition", "linkage_specification"]
    )

    var declarations = DeclarationBuilder()

    /// Takes the tree so the declared-type, declared-function and enum-constant pre-passes run
    /// before the collaborators that read them.
    init(source: String, fileName: String, dialect: CFamilyDialect, root: Node) {
        let context = SourceFileContext(source: source, fileName: fileName)
        let typeReferences = CFamilyTypeReferenceResolver(context: context)

        let declaredTypeNames = TypeNamePrepass(declarationNodeTypes: Self.recordSpecifierKinds)
            .names(in: root) { $0.child(byFieldName: "name").map { $0.text(in: context) } }

        // Collects the simple name behind every `function_declarator` in the file (free functions,
        // prototypes, and member functions alike).
        var declaredFunctionNames: Set<String> = []
        root.walkPreorder { node in
            guard node.nodeType == "function_declarator" else { return }
            let name = typeReferences.lastComponent(
                of: typeReferences.parseDeclarator(node.child(byFieldName: "declarator")).name)
            if !name.isEmpty { declaredFunctionNames.insert(name) }
        }

        // Collects the name of every `enumerator` in the file.
        var declaredEnumConstants: Set<String> = []
        root.walkPreorder { node in
            if node.nodeType == "enumerator", let nameNode = node.child(byFieldName: "name") {
                declaredEnumConstants.insert(nameNode.text(in: context))
            }
        }

        self.context = context
        self.dialect = dialect
        self.typeReferences = typeReferences
        let assignmentSyntax = CFamilyAssignmentSyntax(context: context, declaredEnumConstants: declaredEnumConstants)
        let callSites = CallSiteResolver(syntax: CFamilyCallSiteSyntax(
            context: context, typeReferences: typeReferences, dialect: dialect,
            declaredFunctionNames: declaredFunctionNames))
        self.assignmentSyntax = assignmentSyntax
        self.callSites = callSites
        memberExtractor = CFamilyMemberExtractor(
            context: context, typeReferences: typeReferences, assignmentSyntax: assignmentSyntax,
            callSites: callSites, declaredTypeNames: declaredTypeNames
        )
        assignments = AssignmentResolver(syntax: assignmentSyntax)
        // Bare identifiers, plus the `field_identifier` of a `this->field`/`obj.field` access, are
        // both identifier-shaped nodes.
        fieldReads = FieldReadResolver(context: context, identifierTypes: ["identifier", "field_identifier"])

        declarations.declaredTypeNames = declaredTypeNames
    }

    // MARK: - Public Entry Point

    mutating func extract(from root: Node) -> CodeArtifact {
        walkSourceFile(root)
        declarations.resolveRelationshipNames()
        return declarations.artifact(language: dialect.sourceLanguage, filePath: context.fileName)
    }

    // MARK: - Top-level traversal

    mutating func walkSourceFile(_ node: Node) {
        for child in node.children() {
            visitTopLevel(child)
        }
    }

    /// What is written above a namespace, a linkage block or a conditional-compilation block (an
    /// include guard's file header) documents the block, not each declaration inside it.
    private mutating func visitTopLevel(_ node: Node) {
        switch node.nodeType {
        case "namespace_definition":
            visitNamespace(node)
        case "linkage_specification":
            visitChildrenAsTopLevel(node)
        case "preproc_ifdef", "preproc_if", "preproc_else", "preproc_elif", "preproc_elifdef":
            // Include guards (`#ifndef FOO_H … #endif`) and conditional compilation wrap their
            // guarded declarations as children; descend so those declarations are still seen.
            visitChildrenAsTopLevel(node)
        default:
            let mark = declarations.mark
            visitTopLevelEntity(node)
            let reader = documentation
            let context = context
            declarations.attachDocumentation(since: mark) { reader.documentation(above: node, in: context) }
        }
    }

    private mutating func visitTopLevelEntity(_ node: Node) {
        switch node.nodeType {
        case "declaration":
            visitTopLevelDeclaration(node)
        case "type_definition":
            extractTypedef(node)
        case "function_definition":
            if let function = extractFunctionDefinition(node, defaultAccess: .public) {
                declarations.freestandingFunctions.append(function)
            }
        case "template_declaration":
            visitTemplate(node)
        default:
            appendTopLevelSpecifier(node)
        }
    }

    /// A bare record/enum specifier at file scope (e.g. inside an `extern "C"` block or a namespace).
    private mutating func appendTopLevelSpecifier(_ node: Node) {
        switch node.nodeType {
        case "struct_specifier", "union_specifier", "class_specifier":
            if let decl = extractRecord(node) { declarations.types.append(decl) }
        case "enum_specifier":
            if let decl = extractEnum(node) { declarations.types.append(decl) }
        case "alias_declaration":
            if let decl = aliasDeclaration(node) { declarations.types.append(decl) }
        default:
            break
        }
    }

    /// A top-level `declaration` may define a record/enum (via its `type`), declare global
    /// variables, or declare function prototypes — possibly several at once (`struct Point{…} origin;`).
    private mutating func visitTopLevelDeclaration(_ node: Node) {
        if let typeNode = node.child(byFieldName: "type") {
            switch typeNode.nodeType {
            case "struct_specifier", "union_specifier", "class_specifier":
                if typeNode.child(byFieldName: "body") != nil, let decl = extractRecord(typeNode) {
                    declarations.types.append(decl)
                }
            case "enum_specifier":
                if typeNode.child(byFieldName: "body") != nil, let decl = extractEnum(typeNode) {
                    declarations.types.append(decl)
                }
            default:
                break
            }
        }
        extractTopLevelDeclarators(node)
    }

    // MARK: - Namespaces / templates / linkage

    private mutating func visitNamespace(_ node: Node) {
        let previous = declarations.currentNamespace
        if let nameNode = node.child(byFieldName: "name") {
            let name = nameNode.text(in: context)
            _ = declarations.enter(namespace: previous.map { "\($0).\(name)" } ?? name)
        }
        if let body = node.child(byFieldName: "body") {
            visitChildrenAsTopLevel(body)
        }
        declarations.leave(previous)
    }

    /// A `template_declaration` wraps the entity it parameterises (class/struct, function, or a
    /// plain declaration). Extract the inner entity, attaching the template parameters as generics.
    private mutating func visitTemplate(_ node: Node) {
        let generics = typeReferences.templateParameters(node)
        for child in node.namedChildren() {
            switch child.nodeType {
            case "class_specifier", "struct_specifier", "union_specifier":
                if var decl = extractRecord(child) {
                    decl.genericParameters = generics + decl.genericParameters
                    declarations.types.append(decl)
                }
            case "function_definition":
                if let function = extractFunctionDefinition(child, defaultAccess: .public) {
                    declarations.freestandingFunctions.append(function)
                }
            case "declaration":
                visitTopLevelDeclaration(child)
            case "alias_declaration":
                if var decl = aliasDeclaration(child) {
                    decl.genericParameters = generics + decl.genericParameters
                    declarations.types.append(decl)
                }
            default:
                break
            }
        }
    }

    private mutating func visitChildrenAsTopLevel(_ node: Node) {
        for child in node.children() {
            visitTopLevel(child)
        }
    }
}

// MARK: - Records (struct / union / class), enums, typedefs

extension CFamilyExtractor {

    /// Extracts a `struct`/`union`/`class` specifier into a `TypeDeclaration`. Returns `nil` for an
    /// anonymous specifier (those are named by their enclosing `typedef`, handled separately).
    mutating func extractRecord(_ node: Node, typedefName: String? = nil) -> TypeDeclaration? {
        guard let name = node.child(byFieldName: "name").map({ $0.text(in: context) }) ?? typedefName else {
            return nil
        }
        let typeId = declarations.qualifiedName(name)
        let isClass = node.nodeType == "class_specifier"
        let kind: TypeKind = isClass ? .class : .struct
        let defaultAccess: AccessLevel = isClass ? .private : .public

        let inheritedTypes = baseClasses(of: node)
        declarations.recordSupertypeRelationships(from: typeId, to: inheritedTypes, kind: .inheritance)

        var members: [Member] = []
        var nestedTypes: [TypeDeclaration] = []
        if let body = node.child(byFieldName: "body") {
            // Qualify nested records/enums against this record's id so `struct Inner` nested in
            // `Outer` becomes `Outer.Inner` rather than colliding with a top-level `Inner`.
            let outer = declarations.enter(namespace: typeId)
            defer { declarations.leave(outer) }
            extractRecordBody(body, ownerName: name, defaultAccess: defaultAccess,
                              members: &members, nestedTypes: &nestedTypes)
        }

        // A C++ record with a pure-virtual member (`… = 0;`, recorded as an `.abstract` method) is
        // an abstract base class — the C++ idiom for an interface/protocol. Lift that onto the type
        // so the agnostic abstractness metric counts it like a Java interface.
        let isAbstract = members.contains { $0.modifiers.contains(.abstract) }

        return TypeDeclaration(
            id: typeId, name: name, qualifiedName: typeId, kind: kind,
            accessLevel: .public, modifiers: isAbstract ? [.abstract] : [],
            inheritedTypes: inheritedTypes,
            members: members, nestedTypes: nestedTypes,
            namespace: declarations.currentNamespace, location: node.location(in: context)
        )
    }

    private func baseClasses(of node: Node) -> [TypeReference] {
        guard let clause = node.allChildren(withType: "base_class_clause").first else { return [] }
        var refs: [TypeReference] = []
        for child in clause.namedChildren() {
            switch child.nodeType {
            case "type_identifier", "qualified_identifier", "scoped_type_identifier", "template_type":
                if let ref = typeReferences.baseTypeReference(child) { refs.append(ref) }
            default:
                break
            }
        }
        return refs
    }

    // MARK: - Enums

    mutating func extractEnum(_ node: Node, typedefName: String? = nil) -> TypeDeclaration? {
        guard let name = node.child(byFieldName: "name").map({ $0.text(in: context) }) ?? typedefName else {
            return nil
        }
        let typeId = declarations.qualifiedName(name)
        var cases: [EnumCase] = []
        if let body = node.child(byFieldName: "body") {
            for enumerator in body.namedChildren() where enumerator.nodeType == "enumerator" {
                if let caseName = enumerator.child(byFieldName: "name").map({ $0.text(in: context) }) {
                    cases.append(EnumCase(
                        name: caseName,
                        rawValue: enumerator.child(byFieldName: "value").map { $0.text(in: context) },
                        location: enumerator.location(in: context),
                        documentation: documentation.documentation(above: enumerator, in: context)
                    ))
                }
            }
        }
        return TypeDeclaration(
            id: typeId, name: name, qualifiedName: typeId, kind: .enum,
            accessLevel: .public, enumCases: cases,
            namespace: declarations.currentNamespace, location: node.location(in: context)
        )
    }

    // MARK: - Typedefs

    /// Handles `typedef …`. An anonymous record/enum (`typedef struct { … } Foo;`) is named by the
    /// typedef; a plain alias (`typedef uint32_t Handle;`) becomes a `typeAlias` whose underlying
    /// type drives a dependency edge in enrichment.
    mutating func extractTypedef(_ node: Node) {
        let declarator = typeReferences.parseDeclarator(node.child(byFieldName: "declarator"))
        let aliasName = typeReferences.lastComponent(of: declarator.name)
        guard !aliasName.isEmpty, let typeNode = node.child(byFieldName: "type") else { return }
        if restatesTag(of: typeNode, as: aliasName, declaredBy: node) { return }

        switch typeNode.nodeType {
        case "struct_specifier", "union_specifier", "class_specifier":
            if typeNode.child(byFieldName: "body") != nil {
                if let decl = extractRecord(typeNode, typedefName: aliasName) { declarations.types.append(decl) }
                return
            }
        case "enum_specifier":
            if typeNode.child(byFieldName: "body") != nil {
                if let decl = extractEnum(typeNode, typedefName: aliasName) { declarations.types.append(decl) }
                return
            }
        default:
            break
        }

        let underlying = typeReferences.typeReference(from: typeNode, declarator: declarator)
        declarations.types.append(typeAlias(named: aliasName, of: underlying, declaredBy: node))
    }

    /// `using Alias = T;` — C++'s spelling of a typedef, and the only one that can be templated.
    func aliasDeclaration(_ node: Node) -> TypeDeclaration? {
        guard let nameNode = node.child(byFieldName: "name") else { return nil }
        let aliasName = typeReferences.lastComponent(of: nameNode.text(in: context))
        guard !aliasName.isEmpty else { return nil }
        let underlying = node.child(byFieldName: "type").flatMap { typeReferences.typeReference(fromDescriptor: $0) }
        return typeAlias(named: aliasName, of: underlying, declaredBy: node)
    }

    private func typeAlias(
        named aliasName: String, of underlying: TypeReference?, declaredBy node: Node
    ) -> TypeDeclaration {
        let aliasId = declarations.qualifiedName(aliasName)
        return TypeDeclaration(
            id: aliasId, name: aliasName, qualifiedName: aliasId, kind: .typeAlias,
            accessLevel: .public,
            inheritedTypes: underlying.map { [$0] } ?? [],
            namespace: declarations.currentNamespace, location: node.location(in: context)
        )
    }

    /// Whether a bodyless `typedef struct Node Node;` would declare the id its record already carries.
    private func restatesTag(of typeNode: Node, as aliasName: String, declaredBy node: Node) -> Bool {
        guard node.child(byFieldName: "declarator")?.nodeType == "type_identifier",
              Self.recordSpecifierKinds.contains(typeNode.nodeType ?? ""),
              typeNode.child(byFieldName: "body") == nil,
              let tag = typeNode.child(byFieldName: "name") else { return false }
        return identifier(forTag: tag.text(in: context)) == declarations.qualifiedName(aliasName)
    }

    /// The id a record declared under this tag carries: `::Node` is file scope, `net::Socket` is `net.Socket`.
    private func identifier(forTag tag: String) -> String {
        let rooted = tag.hasPrefix("::")
        let path = (rooted ? String(tag.dropFirst(2)) : tag).replacingOccurrences(of: "::", with: ".")
        return rooted ? path : declarations.qualifiedName(path)
    }
}
