import SwiftSyntax
import AcaiCore

extension CallSiteTracker {
    func parameterBindings(from parameterClause: FunctionParameterClauseSyntax) -> [String: LocalBindingOrigin] {
        var bindings: [String: LocalBindingOrigin] = [:]
        for parameter in signatures.extractParameters(from: parameterClause) {
            bindings[parameter.internalName] = parameter.type.map { .concrete($0.name) } ?? .unproven
        }
        for parameter in parameterClause.parameters {
            if let elementType = callSites.arrayElementType(from: parameter.type) {
                bindings[(parameter.secondName ?? parameter.firstName).text] = .elements(elementType)
            }
        }
        return bindings
    }

    func bindingScope(enclosingTypeName: String? = nil) -> BindingScope {
        BindingScope(
            propertyTypes: callSiteState.propertyMap,
            propertyElementTypes: callSiteState.arrayElementPropertyMap,
            bindings: callSiteState.bindings,
            methodReturns: currentMethodReturns,
            enclosingTypeName: enclosingTypeName)
    }

    func enterBlock(_ block: CodeBlockSyntax) {
        if isElseBranch(block) {
            resetToEnclosingScope()
        }
        enterScope()
        if let loop = block.parent?.as(ForStmtSyntax.self) {
            bindUnproven(DeclaredNames(in: loop.pattern).names)
        } else if let catchClause = block.parent?.as(CatchClauseSyntax.self) {
            bindUnproven(catchClause.catchItems.isEmpty ? ["error"] : DeclaredNames(in: catchClause.catchItems).names)
        }
    }

    func enterIf(_ node: IfExprSyntax) {
        if isElseBranch(node) {
            resetToEnclosingScope()
        }
        enterScope()
    }

    /// An `else` branch sees none of the names its `if` conditions bound.
    private func isElseBranch(_ node: some SyntaxProtocol) -> Bool {
        node.parent?.as(IfExprSyntax.self)?.elseBody?.id == node.id
    }
}
