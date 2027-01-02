import AcaiCore
import AcaiTreeSitter

/// Walks a Java tree-sitter AST and builds its `CodeArtifact`, sequencing collaborators that each
/// own one concern. Every collaborator is built once, in `init`.
struct JavaExtractor {

    /// Java structural decision-point node types for cyclomatic complexity.
    private static let branches = BranchNodeTypes(
        decisions: [
            "if_statement", "for_statement", "enhanced_for_statement", "while_statement", "do_statement",
            "catch_clause", "switch_label"
        ],
        fallbackMarkers: ["switch_label": ["default"]])

    let context: SourceFileContext
    let modifiers: JavaModifiers
    let typeReferences: JavaTypeReferenceResolver
    let parameterExtractor: JavaParameterExtractor
    let memberExtractor: JavaMemberExtractor
    let assignmentSyntax: JavaAssignmentSyntax
    let callSites: CallSiteResolver
    let bodies: BodyWalker
    let documentation = DocumentationReader(
        convention: DocumentationComment(blockOpenings: ["/**"], blockClosing: "*/", continuationMarker: "*"),
        commentNodeTypes: ["block_comment", "line_comment", "comment"]
    )

    var declarations = DeclarationBuilder()

    /// Takes the tree so the declared-type and enum-constant pre-passes run before the collaborators
    /// that read them.
    init(source: String, fileName: String, root: Node) {
        let context = SourceFileContext(source: source, fileName: fileName)
        let declaredTypeNames = TypeNamePrepass(declarationNodeTypes: [
            "class_declaration", "interface_declaration", "enum_declaration",
            "record_declaration", "annotation_type_declaration"
        ]).names(in: root) { $0.child(byFieldName: "name").map { $0.text(in: context) } }

        let declaredEnumConstants = TypeNamePrepass(declarationNodeTypes: ["enum_constant"])
            .names(in: root) { $0.child(byFieldName: "name").map { $0.text(in: context) } }

        self.context = context
        modifiers = JavaModifiers(context: context)
        let typeReferences = JavaTypeReferenceResolver(context: context)
        self.typeReferences = typeReferences
        parameterExtractor = JavaParameterExtractor(
            context: context, typeReferences: typeReferences, modifiers: modifiers)
        memberExtractor = JavaMemberExtractor(context: context)
        assignmentSyntax = JavaAssignmentSyntax(context: context, declaredEnumConstants: declaredEnumConstants)
        let callSiteSyntax = JavaCallSiteSyntax(context: context)
        callSites = CallSiteResolver(syntax: callSiteSyntax)
        // Bare identifiers, and the `field` of a `this.<field>` access, are both `identifier` nodes.
        bodies = BodyWalker(
            context: context, callSites: callSiteSyntax, assignments: assignmentSyntax,
            identifierTypes: ["identifier"], branches: Self.branches)

        declarations.declaredTypeNames = declaredTypeNames
    }

    // MARK: - Public Entry Point

    mutating func extract(from root: Node) -> CodeArtifact {
        walkSourceFile(root)
        declarations.resolveRelationshipNames()
        return declarations.artifact(language: .java, filePath: context.fileName)
    }
}
