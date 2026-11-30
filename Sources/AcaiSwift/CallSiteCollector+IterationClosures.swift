import SwiftSyntax
import AcaiCore

/// Element-type binding for an iteration closure's single parameter, implicit (`specs.map {
/// $0.detected() }`) or named (`specs.filter { spec in spec.isReady() }`).
extension CallSiteCollector {
    private var iterationMethodNames: Set<String> {
        ["map", "compactMap", "flatMap", "filter", "forEach", "allSatisfy", "contains", "first", "sorted"]
    }

    /// Sequence methods answering with the element type they were called on, so a chained receiver's
    /// element survives the hop (`specs.filter { … }.map { $0.detected() }`).
    private var elementPreservingMethodNames: Set<String> {
        ["filter", "sorted", "reversed", "shuffled", "dropFirst", "dropLast", "prefix", "suffix"]
    }

    /// The receiver expression, body and bound parameter name of an iteration call whose closure takes
    /// exactly one parameter — `nil` for a closure taking several (`sorted { $0.x < $1.x }` binds two)
    /// or a method outside `iterationMethodNames`.
    func iterationClosure(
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

    /// The element type an iteration closure's parameter takes from its receiver expression: a binding
    /// (local, parameter or the enclosing type's property), the enclosing type's array-returning
    /// method, or a chain of element-preserving sequence calls over either. A property whose element
    /// isn't provable here defers post-merge via `.ownPropertyElement`; anything else unresolvable
    /// drops the call rather than guessing.
    func elementReceiver(of expr: ExprSyntax, in scope: ArrayElementScope) -> CallReceiver? {
        let unwrapped = unwrappedReceiverBase(expr)
        if let name = bareLowercaseIdentifier(unwrapped) {
            return bindingElementReceiver(named: name, in: scope)
        }
        if let memberAccess = unwrapped.as(MemberAccessExprSyntax.self) {
            return memberAccessElementReceiver(memberAccess, in: scope)
        }
        if let call = unwrapped.as(FunctionCallExprSyntax.self) {
            return callElementReceiver(call, in: scope)
        }
        return nil
    }

    /// The element type name of an `[Element]` annotation, unwrapping `Optional` sugar. `nil` for every
    /// other shape, a nested array and a dictionary included — none names a single element type.
    func arrayElementTypeName(from typeSyntax: TypeSyntax) -> String? {
        if let optional = typeSyntax.as(OptionalTypeSyntax.self) {
            return arrayElementTypeName(from: optional.wrappedType)
        }
        if let implicitlyUnwrapped = typeSyntax.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) {
            return arrayElementTypeName(from: implicitlyUnwrapped.wrappedType)
        }
        guard let array = typeSyntax.as(ArrayTypeSyntax.self) else { return nil }
        return simpleIdentifierTypeName(from: array.element)
    }

    private func bindingElementReceiver(named name: String, in scope: ArrayElementScope) -> CallReceiver? {
        if let elementType = scope.elementType(ofBinding: name) {
            return .type(elementType)
        }
        // A shorthand name (`$0` of an enclosing closure) is never the enclosing type's property.
        guard !name.hasPrefix("$"), scope.enclosingTypeName != nil,
              !scope.knownLocalNames.contains(name)
        else { return nil }
        return .ownPropertyElement(propertyName: name)
    }

    /// `self.specs`, and `specs.lazy` — the one element-preserving hop spelled as a property.
    private func memberAccessElementReceiver(
        _ memberAccess: MemberAccessExprSyntax, in scope: ArrayElementScope
    ) -> CallReceiver? {
        let hop = memberAccess.declName.baseName.text
        guard let base = memberAccess.base else { return nil }
        if hop == "lazy" {
            return elementReceiver(of: base, in: scope)
        }
        guard isSelfReference(base), let elementType = scope.properties[hop] else { return nil }
        return .type(elementType)
    }

    private func callElementReceiver(
        _ call: FunctionCallExprSyntax, in scope: ArrayElementScope
    ) -> CallReceiver? {
        let callee = unwrappedCallee(call.calledExpression)
        if let declRef = callee.as(DeclReferenceExprSyntax.self), let elementType = scope.methodReturns[
            declRef.baseName.text] {
            return .type(elementType)
        }
        guard let memberAccess = callee.as(MemberAccessExprSyntax.self), let base = memberAccess.base else {
            return nil
        }
        let name = memberAccess.declName.baseName.text
        if elementPreservingMethodNames.contains(name) {
            return elementReceiver(of: base, in: scope)
        }
        guard isSelfReference(base), let elementType = scope.methodReturns[name] else { return nil }
        return .type(elementType)
    }

    private func isSelfReference(_ expr: ExprSyntax) -> Bool {
        unwrappedReceiverBase(expr).as(DeclReferenceExprSyntax.self)?.baseName.text == "self"
    }
}
