import SwiftSyntax
import AcaiCore

/// Element-type binding for an iteration closure's single parameter, implicit or named.
extension CallSiteCollector {
    private var iterationMethodNames: Set<String> {
        ["map", "compactMap", "flatMap", "filter", "forEach", "allSatisfy", "contains", "first", "sorted"]
    }

    /// Sequence methods answering with the element type they were called on.
    var elementPreservingMethodNames: Set<String> {
        ["filter", "sorted", "reversed", "shuffled", "dropFirst", "dropLast", "prefix", "suffix"]
    }

    func parameterNames(of closure: ClosureExprSyntax) -> Set<String> {
        guard let signature = closure.signature else { return ["$0"] }
        let declared = DeclaredNames(in: signature).names
        return signature.parameterClause == nil ? declared.union(["$0"]) : declared
    }

    func iterationParameterBinding(
        of closure: ClosureExprSyntax, in scope: BindingScope
    ) -> (name: String, origin: LocalBindingOrigin)? {
        guard let call = closure.parent?.as(FunctionCallExprSyntax.self),
              let iteration = iterationClosure(in: call), iteration.closure.id == closure.id,
              let resolution = elementResolution(of: iteration.receiverBase, in: scope)?.asSequence
        else { return nil }
        switch resolution {
        case .known(let type, _):
            return (iteration.parameterName, .concrete(type.name))
        case .deferred(let chain, _):
            return (iteration.parameterName, .deferred(.memberChain(chain.appending(.element))))
        }
    }

    private func iterationClosure(
        in call: FunctionCallExprSyntax
    ) -> (receiverBase: ExprSyntax, closure: ClosureExprSyntax, parameterName: String)? {
        guard let closure = call.trailingClosure,
              let memberAccess = unwrappedCallee(call.calledExpression).as(MemberAccessExprSyntax.self),
              iterationMethodNames.contains(memberAccess.declName.baseName.text),
              let base = memberAccess.base,
              let parameterName = boundParameterName(of: closure)
        else { return nil }
        return (base, closure, parameterName)
    }

    private func boundParameterName(of closure: ClosureExprSyntax) -> String? {
        guard let parameterClause = closure.signature?.parameterClause else { return "$0" }
        switch parameterClause {
        case .simpleInput(let shorthand):
            guard shorthand.count == 1, let only = shorthand.first else { return nil }
            return only.name.text
        case .parameterClause(let clause):
            guard clause.parameters.count == 1, let only = clause.parameters.first else { return nil }
            return (only.secondName ?? only.firstName).text
        }
    }

    func elementResolution(of expr: ExprSyntax, in scope: BindingScope) -> ArrayElementResolution? {
        if let wrapped = wrappedValue(in: expr) {
            let resolution = elementResolution(of: wrapped.value, in: scope)
            switch wrapped.wrapping {
            case .transparent:
                return resolution
            case .coalesced:
                return resolution?.coalesced
            case .optionalTry:
                return resolution?.chained
            }
        }
        if let chained = expr.as(OptionalChainingExprSyntax.self) {
            return elementResolution(of: chained.expression, in: scope)?.chained
        }
        if let forced = expr.as(ForceUnwrapExprSyntax.self) {
            return elementResolution(of: forced.expression, in: scope)?.unwrapped
        }
        if let name = bareLowercaseIdentifier(expr) {
            return bindingElementResolution(of: expr, named: name, in: scope)
        }
        if let memberAccess = expr.as(MemberAccessExprSyntax.self) {
            return memberAccessElementResolution(memberAccess, in: scope)
        }
        if let call = expr.as(FunctionCallExprSyntax.self) {
            return callElementResolution(call, in: scope)
        }
        return nil
    }

    func arrayElementType(from typeSyntax: TypeSyntax) -> ArrayElementType? {
        if let optional = typeSyntax.as(OptionalTypeSyntax.self) {
            return arrayElementType(from: optional.wrappedType)
                .map { ArrayElementType(name: $0.name, isOptional: true) }
        }
        if let implicitlyUnwrapped = typeSyntax.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) {
            return arrayElementType(from: implicitlyUnwrapped.wrappedType)
                .map { ArrayElementType(name: $0.name, isOptional: true) }
        }
        guard let array = typeSyntax.as(ArrayTypeSyntax.self),
              let name = simpleIdentifierTypeName(from: array.element)
        else { return nil }
        return ArrayElementType(name: name)
    }

    private func bindingElementResolution(
        of expr: ExprSyntax, named name: String, in scope: BindingScope
    ) -> ArrayElementResolution? {
        if let elementType = scope.elementType(ofBinding: name) {
            return .known(elementType, isChained: false)
        }
        if case .deferredElements(let chain) = scope.bindings[name] {
            return .deferred(chain, isChained: false)
        }
        return deferredResolution(of: expr, in: scope)
    }

    private func deferredResolution(of expr: ExprSyntax, in scope: BindingScope) -> ArrayElementResolution? {
        memberChain(of: expr, in: scope).map { .deferred($0, isChained: isOptionallyChained(expr)) }
    }

    /// `self.specs`, and `specs.lazy` — the one element-preserving hop spelled as a property.
    private func memberAccessElementResolution(
        _ memberAccess: MemberAccessExprSyntax, in scope: BindingScope
    ) -> ArrayElementResolution? {
        let hop = memberAccess.declName.baseName.text
        guard let base = memberAccess.base else { return nil }
        if hop == "lazy" {
            return elementResolution(of: base, in: scope)?.asSequence
        }
        guard isSelfReference(base), let elementType = scope.propertyElementTypes[hop] else {
            return deferredResolution(of: ExprSyntax(memberAccess), in: scope)
        }
        return .known(elementType, isChained: false)
    }

    private func callElementResolution(
        _ call: FunctionCallExprSyntax, in scope: BindingScope
    ) -> ArrayElementResolution? {
        let callee = unwrappedCallee(call.calledExpression)
        if let memberAccess = callee.as(MemberAccessExprSyntax.self), let base = memberAccess.base,
           elementPreservingMethodNames.contains(memberAccess.declName.baseName.text) {
            return elementResolution(of: base, in: scope)?.asSequence
        }
        if let elementType = calleeMethodName(call).flatMap({ scope.methodReturns.elements[$0] }) {
            return .known(elementType, isChained: false)
        }
        return deferredResolution(of: ExprSyntax(call), in: scope)
    }

    private func isSelfReference(_ expr: ExprSyntax) -> Bool {
        unwrappedReceiverBase(expr).as(DeclReferenceExprSyntax.self)?.baseName.text == "self"
    }
}
