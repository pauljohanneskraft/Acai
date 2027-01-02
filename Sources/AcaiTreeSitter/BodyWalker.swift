import AcaiCore

/// What one body contributes to its member.
public struct BodyFacts: Sendable {
    public var callSites: [CallSite] = []
    public var assignments: [VariableAssignment] = []
    public var fieldReads: [FieldAccess] = []
    public var referencedTypeNames: [String] = []
    /// `nil` without a body.
    public var cyclomaticComplexity: Int?

    public init() {}
}

/// Reads everything a body says in one walk, where the single-fact resolvers each take their own.
public struct BodyWalker {
    private let context: SourceFileContext
    private let callSites: any CallSiteSyntax
    private let assignments: any AssignmentSyntax
    private let branches: BranchNodeTypes
    private let table: NodeRoleTable

    /// `identifierTypes` are the node types ``FieldReadResolver`` takes.
    public init(
        context: SourceFileContext,
        callSites: any CallSiteSyntax,
        assignments: any AssignmentSyntax,
        identifierTypes: Set<String>,
        branches: BranchNodeTypes
    ) {
        self.context = context
        self.callSites = callSites
        self.assignments = assignments
        self.branches = branches
        table = NodeRoleTable(NodeRoleTypes(
            calls: callSites.callNodeTypes, localBindings: callSites.localBindingNodeTypes,
            assignments: assignments.assignmentNodeTypes, fieldNames: identifierTypes,
            branches: branches.decisions, includesTypeNames: true))
    }

    public func facts(in body: Node?, scope: CallSiteScope) -> BodyFacts {
        var facts = BodyFacts()
        guard let body else { return facts }
        var calls = CallSiteCollector(syntax: callSites, scope: scope)
        var writes = AssignmentCollector(syntax: assignments)
        var reads = FieldReadCollector(context: context, knownProperties: scope.knownPropertyNames)
        var typeNames = TypeNameCollector()
        var complexity = ComplexityCollector(branches: branches)
        body.collect(with: table, readingNamesFrom: context) { visited in
            calls.visit(visited)
            writes.visit(visited)
            reads.visit(visited)
            typeNames.visit(visited)
            complexity.visit(visited)
        }
        facts.callSites = calls.callSites()
        facts.assignments = writes.assignments
        facts.fieldReads = reads.reads
        facts.referencedTypeNames = typeNames.sortedNames
        facts.cyclomaticComplexity = complexity.complexity
        return facts
    }
}
