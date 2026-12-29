import SwiftSyntax
import AcaiCore

/// Paths of member accesses whose types only the merged project can tell.
extension CallSiteCollector {
    func memberChain(of expr: ExprSyntax, in scope: BindingScope) -> MemberChain? {
        if let wrapped = wrappedValue(in: expr) {
            let chain = memberChain(of: wrapped.value, in: scope)
            return wrapped.wrapping == .transparent ? chain : chain?.appending(.unwrapped)
        }
        if let chained = expr.as(OptionalChainingExprSyntax.self) {
            return memberChain(of: chained.expression, in: scope)?.appending(.unwrapped)
        }
        if let forced = expr.as(ForceUnwrapExprSyntax.self) {
            return memberChain(of: forced.expression, in: scope)?.appending(.unwrapped)
        }
        if let name = expr.as(DeclReferenceExprSyntax.self)?.baseName.text, ["self", "Self"].contains(name) {
            return scope.enclosingTypeName.map { _ in MemberChain() }
        }
        if let typePath = capitalizedChainPath(expr) {
            return unlessHidden(MemberChain(rootTypeName: typePath), in: scope)
        }
        if let declRef = expr.as(DeclReferenceExprSyntax.self) {
            return declRef.argumentNames == nil ? memberChain(ofName: declRef.baseName.text, in: scope) : nil
        }
        if let memberAccess = expr.as(MemberAccessExprSyntax.self), let base = memberAccess.base {
            let hop = memberAccess.declName.baseName.text
            return memberChain(of: base, in: scope)?.appending(Int(hop).map { .tupleElement($0) } ?? .property(hop))
        }
        return expr.as(FunctionCallExprSyntax.self).flatMap { memberChain(of: $0, in: scope) }
    }

    /// Whether an optional chain makes the whole of `expr` optional (`store?.items`).
    func isOptionallyChained(_ expr: ExprSyntax) -> Bool {
        if let content = parenthesizedValue(in: expr) { return isOptionallyChained(content) }
        if let wrapped = wrappedValue(in: expr) {
            switch wrapped.wrapping {
            case .transparent:
                return isOptionallyChained(wrapped.value)
            case .coalesced:
                return false
            case .optionalTry:
                return true
            }
        }
        if expr.is(OptionalChainingExprSyntax.self) { return true }
        if let forced = expr.as(ForceUnwrapExprSyntax.self) { return isOptionallyChained(forced.expression) }
        if let call = expr.as(FunctionCallExprSyntax.self) { return isOptionallyChained(call.calledExpression) }
        return expr.as(MemberAccessExprSyntax.self)?.base.map(isOptionallyChained) ?? false
    }

    /// The expression whose value `try`, `await`, parentheses or `??` pass on.
    func wrappedValue(in expr: ExprSyntax) -> (value: ExprSyntax, wrapping: ValueWrapping)? {
        if let attempt = expr.as(TryExprSyntax.self) {
            let isOptional = attempt.questionOrExclamationMark?.tokenKind == .postfixQuestionMark
            return (attempt.expression, isOptional ? .optionalTry : .transparent)
        }
        if let awaited = expr.as(AwaitExprSyntax.self) {
            return (awaited.expression, .transparent)
        }
        if let content = parenthesizedValue(in: expr) {
            // Outside the parentheses the chain is over, so `map` would be `Optional.map`.
            return isOptionallyChained(content) ? nil : (content, .transparent)
        }
        return expr.as(SequenceExprSyntax.self).flatMap(coalescedValue)
    }

    private func parenthesizedValue(in expr: ExprSyntax) -> ExprSyntax? {
        guard let tuple = expr.as(TupleExprSyntax.self), tuple.elements.count == 1 else { return nil }
        return tuple.elements.first?.expression
    }

    /// The last operand of a `??` chain has the type of the result; an array literal leaves it to the one before.
    private func coalescedValue(of sequence: SequenceExprSyntax) -> (value: ExprSyntax, wrapping: ValueWrapping)? {
        let elements = Array(sequence.elements)
        let operators = elements.indices.filter { !$0.isMultiple(of: 2) }.map { elements[$0] }
        guard !operators.isEmpty,
              operators.allSatisfy({ $0.as(BinaryOperatorExprSyntax.self)?.operator.text == "??" }),
              let last = elements.last
        else { return nil }
        guard last.is(ArrayExprSyntax.self) else { return (last, .transparent) }
        return (elements[elements.count - 3], .coalesced)
    }

    private func memberChain(of call: FunctionCallExprSyntax, in scope: BindingScope) -> MemberChain? {
        guard calleeMethodName(call).map(scope.methodReturns.ambiguous.contains) != true else { return nil }
        let callee = unwrappedCallee(call.calledExpression)
        if let typePath = capitalizedChainPath(callee) {
            return unlessHidden(MemberChain(rootTypeName: typePath), in: scope)
        }
        if let name = bareLowercaseIdentifier(callee) {
            guard scope.enclosingTypeName != nil, scope.bindings[name] == nil, scope.propertyTypes[name] == nil
            else { return nil }
            return MemberChain(steps: [.call(name)])
        }
        guard let memberAccess = callee.as(MemberAccessExprSyntax.self), let base = memberAccess.base else {
            return nil
        }
        let name = memberAccess.declName.baseName.text
        // On an array these answer with the array, which `elementResolution` follows.
        guard !elementPreservingMethodNames.contains(name) else { return nil }
        let chain = memberChain(of: base, in: scope)
        return name == "init" ? chain : chain?.appending(.call(name))
    }

    /// `nil` when the body itself declares a type or generic parameter named like the chain's root.
    private func unlessHidden(_ chain: MemberChain, in scope: BindingScope) -> MemberChain? {
        guard let head = chain.rootTypeName?.prefix(while: { $0 != "." }) else { return chain }
        return scope.bindings[String(head)] == nil ? chain : nil
    }

    private func memberChain(ofName name: String, in scope: BindingScope) -> MemberChain? {
        if let origin = scope.bindings[name] {
            switch origin {
            case .concrete(let type):
                return unlessHidden(MemberChain(rootTypeName: type.withoutExistentialKeyword), in: scope)
            case .deferred(let receiver):
                return receiver.deferredChain.flatMap { unlessHidden($0, in: scope) }
            case .elements, .deferredElements, .unproven:
                return nil
            }
        }
        guard !name.hasPrefix("$"), scope.enclosingTypeName != nil else { return nil }
        if let type = scope.propertyTypes[name], !type.hasPrefix("(") {
            return MemberChain(rootTypeName: type.withoutExistentialKeyword)
        }
        return MemberChain(steps: [.property(name)])
    }
}

enum ValueWrapping {
    case transparent
    /// Unwrapped by a default value.
    case coalesced
    case optionalTry
}

private extension String {
    /// `any Loader` and `some Loader` have the members of `Loader`.
    var withoutExistentialKeyword: String {
        for keyword in ["any ", "some "] where hasPrefix(keyword) {
            return String(dropFirst(keyword.count))
        }
        return self
    }
}
