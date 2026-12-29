import SwiftSyntax

/// Opens and closes the scopes a body's local bindings live in; subclasses record what they contain.
class LexicalScopeVisitor: SyntaxVisitor {
    let scope: CallSiteTracker

    init(scope: CallSiteTracker) {
        self.scope = scope
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind {
        scope.enterBlock(node)
        return .visitChildren
    }

    override func visitPost(_ node: CodeBlockSyntax) {
        scope.exitScope()
    }

    override func visit(_ node: CodeBlockItemListSyntax) -> SyntaxVisitorContinueKind {
        scope.bindUnproven(Set(node.compactMap { item in
            item.item.as(DeclSyntax.self)?.asProtocol(NamedDeclSyntax.self)?.name.text
        }))
        return .visitChildren
    }

    override func visit(_ node: AccessorDeclSyntax) -> SyntaxVisitorContinueKind {
        scope.enterScope()
        if let parameter = node.parameters?.name.text {
            scope.bindUnproven([parameter])
        }
        return .visitChildren
    }

    override func visitPost(_ node: AccessorDeclSyntax) {
        scope.exitScope()
    }

    override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
        scope.enterIf(node)
        return .visitChildren
    }

    override func visitPost(_ node: IfExprSyntax) {
        scope.exitScope()
    }

    override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
        scope.enterScope()
        return .visitChildren
    }

    override func visitPost(_ node: WhileStmtSyntax) {
        scope.exitScope()
    }

    override func visit(_ node: SwitchCaseSyntax) -> SyntaxVisitorContinueKind {
        scope.enterScope()
        scope.bindUnproven(DeclaredNames(in: node.label).names)
        return .visitChildren
    }

    override func visitPost(_ node: SwitchCaseSyntax) {
        scope.exitScope()
    }

    override func visitPost(_ node: MatchingPatternConditionSyntax) {
        scope.bindUnproven(DeclaredNames(in: node.pattern).names)
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        scope.enterClosure(node)
        return .visitChildren
    }

    override func visitPost(_ node: ClosureExprSyntax) {
        scope.exitScope()
    }
}
