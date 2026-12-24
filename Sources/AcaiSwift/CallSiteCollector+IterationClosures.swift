import SwiftSyntax
import AcaiCore

/// Element-type binding for an iteration closure's single parameter, implicit or named.
extension CallSiteCollector {
    private var iterationMethodNames: Set<String> {
        ["map", "compactMap", "flatMap", "filter", "forEach", "allSatisfy", "contains", "first", "sorted"]
    }

    /// Sequence methods answering with the element type they were called on.
    private var elementPreservingMethodNames: Set<String> {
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
        case .ownProperty(let propertyName):
            return (iteration.parameterName, .deferred(.ownPropertyElement(propertyName: propertyName)))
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
        if let chained = expr.as(OptionalChainingExprSyntax.self) {
            return elementResolution(of: chained.expression, in: scope)?.chained
        }
        if let forced = expr.as(ForceUnwrapExprSyntax.self) {
            return elementResolution(of: forced.expression, in: scope)?.unwrapped
        }
        if let name = bareLowercaseIdentifier(expr) {
            return bindingElementResolution(named: name, in: scope)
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

    private func bindingElementResolution(named name: String, in scope: BindingScope) -> ArrayElementResolution? {
        if let elementType = scope.elementType(ofBinding: name) {
            return .known(elementType, isChained: false)
        }
        guard !name.hasPrefix("$"), scope.enclosingTypeName != nil, scope.bindings[name] == nil else { return nil }
        return .ownProperty(name)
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
        guard isSelfReference(base), let elementType = scope.propertyElementTypes[hop] else { return nil }
        return .known(elementType, isChained: false)
    }

    private func callElementResolution(
        _ call: FunctionCallExprSyntax, in scope: BindingScope
    ) -> ArrayElementResolution? {
        let callee = unwrappedCallee(call.calledExpression)
        if let declRef = callee.as(DeclReferenceExprSyntax.self) {
            return scope.methodReturns.elements[declRef.baseName.text].map { .known($0, isChained: false) }
        }
        guard let memberAccess = callee.as(MemberAccessExprSyntax.self), let base = memberAccess.base else {
            return nil
        }
        let name = memberAccess.declName.baseName.text
        if elementPreservingMethodNames.contains(name) {
            return elementResolution(of: base, in: scope)?.asSequence
        }
        guard isSelfReference(base) else { return nil }
        return scope.methodReturns.elements[name].map { .known($0, isChained: false) }
    }

    private func isSelfReference(_ expr: ExprSyntax) -> Bool {
        unwrappedReceiverBase(expr).as(DeclReferenceExprSyntax.self)?.baseName.text == "self"
    }
}
