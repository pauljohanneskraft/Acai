import SwiftSyntax
import AcaiCore

/// Collects call sites, writes and field reads inside a property's accessor bodies (`var body: some View { … }`).
/// Runs as a dedicated walk rather than having `DeclarationVisitor` descend into the accessor, so
/// member extraction for a `var` stays a single `.skipChildren` step.
final class AccessorCallSiteWalker: LexicalScopeVisitor {
    var analysis: PropertyBodyAnalysis {
        PropertyBodyAnalysis(
            callSites: scope.callSiteState.pendingCallSites,
            assignments: scope.callSiteState.pendingAssignments,
            fieldReads: scope.callSiteState.pendingFieldReads,
            deferredFieldReads: scope.callSiteState.pendingDeferredFieldReads)
    }

    /// A type declared in the body has its own `self` and members, so its calls aren't the accessor's.
    override func visit(_ node: MemberBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visitPost(_ node: VariableDeclSyntax) {
        scope.endLocalBindings(node.bindings)
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        scope.enterNestedFunction(node)
        return .visitChildren
    }

    override func visitPost(_ node: FunctionDeclSyntax) {
        scope.exitScope()
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        scope.recordCallSite(from: node, scope: .functionBody, topLevelGlobalPropertyMap: [:])
        return .visitChildren
    }

    override func visit(_ node: SubscriptCallExprSyntax) -> SyntaxVisitorContinueKind {
        scope.recordSubscriptCallSite(from: node, scope: .functionBody, topLevelGlobalPropertyMap: [:])
        return .visitChildren
    }

    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        scope.recordAssignment(from: node)
        return .visitChildren
    }

    override func visit(_ node: OptionalBindingConditionSyntax) -> SyntaxVisitorContinueKind {
        scope.beginConditionBinding(node)
        return .visitChildren
    }

    override func visitPost(_ node: OptionalBindingConditionSyntax) {
        scope.endConditionBinding(node)
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        scope.recordFieldReadAndMethodReference(from: node)
        return .visitChildren
    }
}
