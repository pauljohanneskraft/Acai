import AcaiCore
import AcaiTreeSitter

// MARK: - Body & Member Extraction

extension JavaExtractor {

    private static let fieldNodeTypes: Set<String> = ["field_declaration", "constant_declaration"]

    /// An enum keeps its methods and fields under an `enum_body_declarations` child.
    private func declarationChildren(ofBody node: Node) -> [Node] {
        let children = node.children()
        guard let nested = children.first(where: { $0.nodeType == "enum_body_declarations" }) else {
            return children
        }
        return children + nested.children()
    }

    private func fields(inBody node: Node) -> [Member] {
        declarationChildren(ofBody: node)
            .filter { $0.nodeType.map(Self.fieldNodeTypes.contains) == true }
            .flatMap { fieldMembers(from: $0, scope: nil) }
    }

    private func methodReturnTypes(inBody node: Node) -> [String: String] {
        var returnTypes = UnambiguousTypeNames()
        for child in declarationChildren(ofBody: node) where child.nodeType == "method_declaration" {
            guard let nameNode = child.child(byFieldName: "name"),
                  let typeNode = child.child(byFieldName: "type"),
                  let typeName = typeReferences.extractTypeReference(typeNode)?.name
            else { continue }
            returnTypes.record(typeName, for: nameNode.text(in: context))
        }
        return returnTypes.resolved
    }

    mutating func extractNestedTypeFromChild(
        _ child: Node,
        nodeType: String,
        parentQualifiedName: String
    ) -> TypeDeclaration? {
        // Parent type's qualified name as namespace, so nested types get correct IDs.
        let outer = declarations.enter(namespace: parentQualifiedName)
        defer { declarations.leave(outer) }

        switch nodeType {
        case "class_declaration":
            return extractClassDeclaration(child)
        case "interface_declaration":
            return extractInterfaceDeclaration(child)
        case "enum_declaration":
            return extractEnumDeclaration(child)
        case "record_declaration":
            return extractRecordDeclaration(child)
        case "annotation_type_declaration":
            return extractAnnotationTypeDeclaration(child)
        default:
            return nil
        }
    }

    // MARK: - Unified Body Dispatch

    private enum BodyChildRole {
        case method
        case constructor
        case field
        case initializerBlock
        case nestedType
        case enumConstant
        case enumBodyDeclarations
        case annotationTypeElement
    }

    private static let classBodyDispatch: [String: BodyChildRole] = [
        "method_declaration": .method,
        "constructor_declaration": .constructor,
        "field_declaration": .field,
        "static_initializer": .initializerBlock,
        "block": .initializerBlock,
        "class_declaration": .nestedType,
        "interface_declaration": .nestedType,
        "enum_declaration": .nestedType,
        "record_declaration": .nestedType,
        "annotation_type_declaration": .nestedType
    ]

    private static let interfaceBodyDispatch: [String: BodyChildRole] = [
        "method_declaration": .method,
        "constant_declaration": .field,
        "field_declaration": .field,
        "class_declaration": .nestedType,
        "interface_declaration": .nestedType,
        "enum_declaration": .nestedType,
        "record_declaration": .nestedType,
        "annotation_type_declaration": .nestedType
    ]

    private static let enumBodyDispatch: [String: BodyChildRole] = [
        "enum_constant": .enumConstant,
        "enum_body_declarations": .enumBodyDeclarations,
        "method_declaration": .method,
        "constructor_declaration": .constructor,
        "field_declaration": .field,
        "static_initializer": .initializerBlock,
        "block": .initializerBlock,
        "class_declaration": .nestedType,
        "interface_declaration": .nestedType
    ]

    private static let annotationTypeBodyDispatch: [String: BodyChildRole] = [
        "annotation_type_element_declaration": .annotationTypeElement,
        "field_declaration": .field,
        "constant_declaration": .field,
        "class_declaration": .nestedType,
        "interface_declaration": .nestedType,
        "enum_declaration": .nestedType
    ]

    private func appendIfPresent<T>(_ value: T?, to array: inout [T]) {
        if let value { array.append(value) }
    }

    struct BodyExtractionContext {
        var body = TypeBodyContext()
        let parentQualifiedName: String
        var scope: CallSiteScope = CallSiteScope()
        var memberDefaults: JavaMemberDefaults = .classBody
    }

    private mutating func extractBodyMembers(
        _ node: Node,
        context: inout BodyExtractionContext,
        dispatch: [String: BodyChildRole]
    ) {
        for (child, role) in NodeDispatch(dispatch).matches(in: node) {
            guard let nodeType = child.nodeType else { continue }
            dispatchBodyChild(role, child: child, nodeType: nodeType, context: &context)
        }
    }

    private mutating func dispatchBodyChild(
        _ role: BodyChildRole,
        child: Node,
        nodeType: String,
        context: inout BodyExtractionContext
    ) {
        let mark = context.body.mark
        appendBodyChild(role, child: child, nodeType: nodeType, context: &context)
        context.body.attachDocumentation(since: mark) {
            documentation.documentation(above: child, in: self.context)
        }
    }

    private mutating func appendBodyChild(
        _ role: BodyChildRole,
        child: Node,
        nodeType: String,
        context: inout BodyExtractionContext
    ) {
        switch role {
        case .method:
            appendIfPresent(
                extractMethodDeclaration(child, scope: context.scope, defaults: context.memberDefaults),
                to: &context.body.members
            )
        case .constructor:
            context.body.members.append(extractConstructorDeclaration(child, scope: context.scope))
        case .field:
            context.body.members.append(
                contentsOf: fieldMembers(from: child, scope: context.scope, defaults: context.memberDefaults)
            )
        case .initializerBlock:
            // A `static { … }` / instance `{ … }` initializer block. Its calls run during
            // construction, so record them on an `.initializer` member, never a dead-code candidate.
            context.body.members.append(
                Member(
                    name: "init", kind: .initializer, accessLevel: .internal,
                    location: child.location(in: self.context),
                    callSites: callSites.callSites(in: child, scope: context.scope)
                )
            )
        case .nestedType:
            appendIfPresent(
                extractNestedTypeFromChild(
                    child, nodeType: nodeType,
                    parentQualifiedName: context.parentQualifiedName
                ).map { context.memberDefaults.nestedType($0) },
                to: &context.body.nestedTypes
            )
        case .enumConstant:
            appendIfPresent(extractEnumConstant(child), to: &context.body.enumCases)
            appendIfPresent(
                extractEnumConstantBody(child, enumQualifiedName: context.parentQualifiedName),
                to: &context.body.nestedTypes
            )
        case .enumBodyDeclarations:
            extractClassBody(child, context: &context)
        case .annotationTypeElement:
            appendIfPresent(
                extractAnnotationTypeElement(child, defaults: context.memberDefaults),
                to: &context.body.members
            )
        }
    }

    // MARK: - Body Extraction Wrappers

    mutating func extractClassBody(
        _ node: Node,
        context: inout BodyExtractionContext
    ) {
        extractBody(node, context: &context, dispatch: Self.classBodyDispatch, defaults: .classBody)
    }

    mutating func extractInterfaceBody(
        _ node: Node,
        context: inout BodyExtractionContext
    ) {
        extractBody(node, context: &context, dispatch: Self.interfaceBodyDispatch, defaults: .interfaceBody)
    }

    mutating func extractEnumBody(
        _ node: Node,
        context: inout BodyExtractionContext
    ) {
        extractBody(node, context: &context, dispatch: Self.enumBodyDispatch, defaults: .classBody)
    }

    mutating func extractAnnotationTypeBody(
        _ node: Node,
        context: inout BodyExtractionContext
    ) {
        extractBody(
            node, context: &context, dispatch: Self.annotationTypeBodyDispatch, defaults: .interfaceBody
        )
    }

    private mutating func extractBody(
        _ node: Node,
        context: inout BodyExtractionContext,
        dispatch: [String: BodyChildRole],
        defaults: JavaMemberDefaults
    ) {
        context.scope = TypeBodyContext(members: context.body.members + fields(inBody: node))
            .callSiteScope(knownTypeNames: declarations.declaredTypeNames)
        context.scope.knownMethodReturnTypes = methodReturnTypes(inBody: node)
        context.memberDefaults = defaults
        extractBodyMembers(node, context: &context, dispatch: dispatch)
    }

    private func extractAnnotationTypeElement(_ node: Node, defaults: JavaMemberDefaults) -> Member? {
        let modifierInfo = defaults.method(modifiers.info(fromParentOf: node), hasBody: false)
        let returnType = node.child(byFieldName: "type").flatMap { typeReferences.extractTypeReference($0) }
        return memberExtractor.annotationTypeElement(node, modifierInfo: modifierInfo, returnType: returnType)
    }

    // MARK: - Enum Constant

    private func extractEnumConstant(_ node: Node) -> EnumCase? {
        guard let nameNode = node.child(byFieldName: "name") else { return nil }
        let name = nameNode.text(in: context)
        guard !name.isEmpty else { return nil }

        return EnumCase(
            name: name,
            rawValue: node.child(byFieldName: "arguments")?.argumentListText(in: context),
            location: node.location(in: context)
        )
    }

    private mutating func extractEnumConstantBody(_ node: Node, enumQualifiedName: String) -> TypeDeclaration? {
        guard let bodyNode = node.child(byFieldName: "body"),
              let nameNode = node.child(byFieldName: "name")
        else { return nil }
        let name = nameNode.text(in: context)
        guard !name.isEmpty else { return nil }

        let outer = declarations.enter(namespace: enumQualifiedName)
        defer { declarations.leave(outer) }

        let qualifiedTypeName = declarations.qualifiedName(name)
        let superType = TypeReference(name: enumQualifiedName)
        declarations.recordSupertypeRelationships(
            from: qualifiedTypeName, to: [superType], kind: .inheritance
        )

        var bodyContext = BodyExtractionContext(parentQualifiedName: qualifiedTypeName)
        extractClassBody(bodyNode, context: &bodyContext)

        return TypeDeclaration(
            id: qualifiedTypeName, name: name, qualifiedName: qualifiedTypeName, kind: .class,
            accessLevel: .public, modifiers: [.static, .final], inheritedTypes: [superType],
            members: bodyContext.body.members, enumCases: bodyContext.body.enumCases,
            nestedTypes: bodyContext.body.nestedTypes,
            namespace: declarations.currentNamespace, location: node.location(in: context)
        )
    }

    // MARK: - Method Declaration

    func extractMethodDeclaration(
        _ node: Node,
        scope: CallSiteScope = CallSiteScope(),
        defaults: JavaMemberDefaults
    ) -> Member? {
        let body = node.child(byFieldName: "body")
        let modifierInfo = defaults.method(modifiers.info(fromParentOf: node), hasBody: body != nil)
        let returnType = node.child(byFieldName: "type").flatMap { typeReferences.extractTypeReference($0) }
        let generics = typeReferences.extractTypeParameters(from: node)
        let parameters = node.child(byFieldName: "parameters").map { parameterExtractor.parameters($0) } ?? []

        let mergedScope = scope.merging(parameters: parameters)

        return memberExtractor.methodDeclaration(
            node,
            signature: .init(
                modifierInfo: modifierInfo, generics: generics, parameters: parameters, returnType: returnType),
            references: .init(
                callSites: callSites.callSites(in: body, scope: mergedScope),
                assignments: assignments.assignments(in: body),
                fieldReads: fieldReads.reads(in: body, scope: scope),
                referencedTypeNames: body?.referencedTypeNames(in: context) ?? [],
                cyclomaticComplexity: body?.cyclomaticComplexity(
                    branchKinds: Self.branchNodeKinds, fallbackMarkers: Self.complexityFallbackMarkers)
            )
        )
    }

    // MARK: - Constructor Declaration

    func extractConstructorDeclaration(
        _ node: Node,
        scope: CallSiteScope = CallSiteScope()
    ) -> Member {
        let modifierInfo = modifiers.info(fromParentOf: node)
        let generics = typeReferences.extractTypeParameters(from: node)
        let parameters = node.child(byFieldName: "parameters").map { parameterExtractor.parameters($0) } ?? []

        let body = node.child(byFieldName: "body")
        let mergedScope = scope.merging(parameters: parameters)

        return memberExtractor.constructorDeclaration(
            node,
            signature: .init(modifierInfo: modifierInfo, generics: generics, parameters: parameters),
            references: .init(
                callSites: callSites.callSites(in: body, scope: mergedScope),
                assignments: assignments.assignments(in: body),
                fieldReads: fieldReads.reads(in: body, scope: scope),
                referencedTypeNames: body?.referencedTypeNames(in: context) ?? [],
                cyclomaticComplexity: body?.cyclomaticComplexity(
                    branchKinds: Self.branchNodeKinds, fallbackMarkers: Self.complexityFallbackMarkers)
            )
        )
    }

    // MARK: - Field Declaration

    /// `scope` is `nil` for the type-body pre-pass (only each field's type is read; references are
    /// left empty rather than resolving real call sites against a scope that isn't ready yet).
    private func fieldMembers(
        from node: Node, scope: CallSiteScope?, defaults: JavaMemberDefaults = .classBody
    ) -> [Member] {
        let modifierInfo = defaults.field(modifiers.info(fromParentOf: node))
        let nodeLoc = node.location(in: context)
        let fieldType = node.child(byFieldName: "type").flatMap { typeReferences.extractTypeReference($0) }

        // Collect all variable_declarator children (handles: int x, y, z;)
        let declarators = node.allChildren(withType: "variable_declarator")
        let declaratorNodes = declarators.isEmpty
            ? node.child(byFieldName: "declarator").map { [$0] } ?? [] // Fallback: try declarator field name
            : declarators

        return declaratorNodes.compactMap { declarator in
            memberExtractor.fieldMember(
                declarator, fieldType: fieldType, modifierInfo: modifierInfo, location: nodeLoc,
                references: scope.map { fieldValueReferences(for: declarator, scope: $0) } ?? .init()
            )
        }
    }

    private func fieldValueReferences(
        for declarator: Node, scope: CallSiteScope
    ) -> JavaMemberExtractor.ValueReferences {
        let value = declarator.child(byFieldName: "value")
        return .init(
            callSites: callSites.callSites(in: value, scope: scope),
            initialValue: value.map { assignmentSyntax.classifyValue($0) },
            referencedTypeNames: value?.referencedTypeNames(in: context) ?? []
        )
    }
}
