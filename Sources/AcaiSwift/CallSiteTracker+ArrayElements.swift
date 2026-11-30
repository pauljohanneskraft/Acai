import SwiftSyntax
import AcaiCore

/// The read-only element-type lookups behind an iteration closure's parameter binding.
extension CallSiteTracker {
    /// The `returnTypes(in:)` counterpart for `[Element]`-returning methods.
    func arrayElementReturnTypes(in memberBlock: MemberBlockSyntax) -> [String: String] {
        var elementTypes = UnambiguousTypeNames()
        for item in memberBlock.members {
            guard let function = item.decl.as(FunctionDeclSyntax.self),
                  let returnClause = function.signature.returnClause,
                  let name = callSites.arrayElementTypeName(from: returnClause.type)
            else { continue }
            elementTypes.record(name, for: function.name.text)
        }
        return elementTypes.resolved
    }

    func arrayElementParameterMap(from parameterClause: FunctionParameterClauseSyntax) -> [String: String] {
        var map: [String: String] = [:]
        for parameter in parameterClause.parameters {
            if let elementType = callSites.arrayElementTypeName(from: parameter.type) {
                map[(parameter.secondName ?? parameter.firstName).text] = elementType
            }
        }
        return map
    }

    func arrayElementScope(enclosingTypeName: String?) -> ArrayElementScope {
        ArrayElementScope(
            properties: callSiteState.arrayElementPropertyMap,
            parameters: callSiteState.arrayElementParameterMap,
            locals: callSiteState.arrayElementLocalMap,
            methodReturns: currentMethodArrayElementReturnTypes,
            enclosingTypeName: enclosingTypeName,
            knownLocalNames: callSiteState.knownLocalNames)
    }
}
