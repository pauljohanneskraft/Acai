import AcaiCore

/// One node of a body walk, with its source text when it is a name some collector reads.
struct BodyNode {
    let node: Node
    let roles: NodeRoles
    let name: String?
}

extension Node {
    /// `context` is only needed when `table` has roles for names.
    func collect(
        with table: NodeRoleTable, readingNamesFrom context: SourceFileContext? = nil, _ visit: (BodyNode) -> Void
    ) {
        walkPreorder { node in
            let roles = table.roles(of: node)
            let isName = !roles.isDisjoint(with: [.fieldName, .typeName])
            visit(BodyNode(node: node, roles: roles, name: isName ? context.map(node.text) : nil))
        }
    }
}

/// Resolves calls after the walk, because a local bound later in the body types an earlier receiver too.
struct CallSiteCollector {
    let syntax: any CallSiteSyntax
    let scope: CallSiteScope
    private var calls: [Node] = []
    private var locals: [String: String] = [:]

    init(syntax: any CallSiteSyntax, scope: CallSiteScope) {
        self.syntax = syntax
        self.scope = scope
    }

    mutating func visit(_ visited: BodyNode) {
        if visited.roles.contains(.call) { calls.append(visited.node) }
        if visited.roles.contains(.localBinding),
           let local = syntax.localBinding(at: visited.node, scope: scope), !local.name.isEmpty, !local.type.isEmpty {
            locals[local.name] = local.type
        }
    }

    func callSites() -> [CallSite] {
        let merged = scope.merging(locals: locals)
        return calls.compactMap { node in
            guard var site = syntax.resolveCallSite(node, scope: merged) else { return nil }
            site.arguments = syntax.callArguments(of: node)
            return site
        }
    }
}

struct AssignmentCollector {
    let syntax: any AssignmentSyntax
    private(set) var assignments: [VariableAssignment] = []

    init(syntax: any AssignmentSyntax) {
        self.syntax = syntax
    }

    mutating func visit(_ visited: BodyNode) {
        if visited.roles.contains(.assignment), let assignment = syntax.resolveAssignment(visited.node) {
            assignments.append(assignment)
        }
    }
}

struct FieldReadCollector {
    let context: SourceFileContext
    let knownProperties: Set<String>
    private(set) var reads: [FieldAccess] = []
    private var receiver = ReceiverWindow()

    init(context: SourceFileContext, knownProperties: Set<String>) {
        self.context = context
        self.knownProperties = knownProperties
    }

    mutating func visit(_ visited: BodyNode) {
        guard !knownProperties.isEmpty else { return }
        if visited.roles.contains(.fieldName), let name = visited.name, knownProperties.contains(name),
           receiver.isOwn(in: context) {
            reads.append(FieldAccess(name: name, receiver: nil, location: visited.node.location(in: context)))
        }
        // Every token feeds the window; a name is classified before its own tokens, as it need not be a leaf.
        if visited.node.childCount == 0 { receiver.push(visited.node) }
    }
}

/// The two tokens before a name: it is an own-field read unless an access operator follows a non-`self` receiver.
private struct ReceiverWindow {
    private static let accessOperators: Set<String> = [".", "?.", "!.", "->", "::"]
    private static let selfNames: Set<String> = ["self", "this"]
    private var previous: Node?
    private var beforePrevious: Node?

    func isOwn(in context: SourceFileContext) -> Bool {
        guard let previous, Self.accessOperators.contains(previous.text(in: context)) else { return true }
        return beforePrevious.map { Self.selfNames.contains($0.text(in: context)) } ?? false
    }

    mutating func push(_ token: Node) {
        beforePrevious = previous
        previous = token
    }
}

struct TypeNameCollector {
    private var names: Set<String> = []

    /// Sorted, because two parses of the same file must compare equal.
    var sortedNames: [String] { names.sorted() }

    mutating func visit(_ visited: BodyNode) {
        if visited.roles.contains(.typeName), let name = visited.name { names.insert(name) }
    }
}

struct ComplexityCollector {
    let branches: BranchNodeTypes
    private(set) var complexity = 1

    init(branches: BranchNodeTypes) {
        self.branches = branches
    }

    mutating func visit(_ visited: BodyNode) {
        if visited.roles.contains(.branch), !branches.isFallback(visited.node) { complexity += 1 }
    }
}
