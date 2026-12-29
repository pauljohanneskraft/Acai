import SwiftSyntax
import AcaiCore

/// Local/guard-let binding type resolution.
extension CallSiteCollector {
    /// For a walker without a binding scope.
    func localBinding(from binding: PatternBindingSyntax) -> (name: String, origin: LocalBindingOrigin)? {
        guard let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else { return nil }
        return localBindingType(
            name: name, typeAnnotation: binding.typeAnnotation?.type,
            initializerValue: binding.initializer?.value, methodReturnTypes: [:],
            ambiguousMethodNames: [])
    }

    /// Every name the pattern declares, `.unproven` where its type is.
    func localBindings(
        from binding: PatternBindingSyntax, in scope: BindingScope
    ) -> [String: LocalBindingOrigin] {
        localBindings(
            pattern: binding.pattern, typeAnnotation: binding.typeAnnotation?.type,
            initializerValue: binding.initializer?.value, isUnwrapping: false, in: scope)
    }

    /// Binds the unwrapped value.
    func localBindings(
        from binding: OptionalBindingConditionSyntax, in scope: BindingScope
    ) -> [String: LocalBindingOrigin] {
        let shorthand = binding.pattern.as(IdentifierPatternSyntax.self).map {
            ExprSyntax(DeclReferenceExprSyntax(baseName: $0.identifier.trimmed))
        }
        return localBindings(
            pattern: binding.pattern, typeAnnotation: binding.typeAnnotation?.type,
            initializerValue: binding.initializer?.value ?? shorthand, isUnwrapping: true, in: scope)
    }

    private func localBindings(
        pattern: PatternSyntax, typeAnnotation: TypeSyntax?, initializerValue: ExprSyntax?, isUnwrapping: Bool,
        in scope: BindingScope
    ) -> [String: LocalBindingOrigin] {
        var origins = Dictionary(
            DeclaredNames(in: pattern).names.map { ($0, LocalBindingOrigin.unproven) }, uniquingKeysWith: { $1 })
        if let name = pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
            origins[name] = localBindingOrigin(
                name: name, typeAnnotation: typeAnnotation, initializerValue: initializerValue,
                isUnwrapping: isUnwrapping, in: scope) ?? .unproven
        } else if let tuple = pattern.as(TuplePatternSyntax.self), typeAnnotation == nil,
                  let chain = initializerValue.flatMap({ memberChain(of: $0, in: scope) }) {
            origins.merge(tupleElementOrigins(of: tuple, from: chain)) { $1 }
        }
        return origins
    }

    /// A labelled pattern may name the elements out of order, so it proves none of them.
    private func tupleElementOrigins(
        of tuple: TuplePatternSyntax, from chain: MemberChain
    ) -> [String: LocalBindingOrigin] {
        guard tuple.elements.allSatisfy({ $0.label == nil }) else { return [:] }
        var origins: [String: LocalBindingOrigin] = [:]
        for (position, element) in tuple.elements.enumerated() {
            let elementChain = chain.appending(.tupleElement(position))
            if let name = element.pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
                origins[name] = .deferred(.memberChain(elementChain))
            } else if let nested = element.pattern.as(TuplePatternSyntax.self) {
                origins.merge(tupleElementOrigins(of: nested, from: elementChain)) { $1 }
            }
        }
        return origins
    }

    private func localBindingOrigin(
        name: String, typeAnnotation: TypeSyntax?, initializerValue: ExprSyntax?, isUnwrapping: Bool,
        in scope: BindingScope
    ) -> LocalBindingOrigin? {
        if let typeAnnotation, let elementType = arrayElementType(from: typeAnnotation) {
            return .elements(elementType)
        }
        if typeAnnotation == nil, let initializerValue {
            if let aliased = aliasedOrigin(of: initializerValue, in: scope) {
                return aliased.unwrapping(isUnwrapping)
            }
            if case .known(let type, let isChained) = elementResolution(of: initializerValue, in: scope) {
                let isOptional = !isUnwrapping && (type.isOptional || isChained)
                return .elements(ArrayElementType(name: type.name, isOptional: isOptional))
            }
        }
        return localBindingType(
            name: name, typeAnnotation: typeAnnotation, initializerValue: initializerValue,
            methodReturnTypes: scope.methodReturns.scalar, ambiguousMethodNames: scope.methodReturns.ambiguous
        )?.origin.unwrapping(isUnwrapping)
            ?? (typeAnnotation == nil ? initializerValue : nil).flatMap {
                deferredOrigin(of: $0, isUnwrapping: isUnwrapping, in: scope)
            }
    }

    /// `nil` for a value an optional chain leaves optional, since the chain can't say so.
    private func deferredOrigin(
        of value: ExprSyntax, isUnwrapping: Bool, in scope: BindingScope
    ) -> LocalBindingOrigin? {
        guard isUnwrapping || !isOptionallyChained(value) else { return nil }
        if let chain = memberChain(of: value, in: scope) {
            return LocalBindingOrigin.deferred(.memberChain(chain)).unwrapping(isUnwrapping)
        }
        guard case .deferred(let chain, let isChained) = elementResolution(of: value, in: scope),
              isUnwrapping || !isChained
        else { return nil }
        return LocalBindingOrigin.deferredElements(chain).unwrapping(isUnwrapping)
    }

    private func aliasedOrigin(of value: ExprSyntax, in scope: BindingScope) -> LocalBindingOrigin? {
        if let declRef = value.as(DeclReferenceExprSyntax.self), let name = bareLowercaseIdentifier(value) {
            guard declRef.argumentNames == nil else { return nil }
            return scope.bindings[name] ?? propertyOrigin(named: name, in: scope)
        }
        guard let memberAccess = value.as(MemberAccessExprSyntax.self),
              memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == "self"
        else { return nil }
        return propertyOrigin(named: memberAccess.declName.baseName.text, in: scope)
    }

    private func propertyOrigin(named name: String, in scope: BindingScope) -> LocalBindingOrigin? {
        if let elementType = scope.propertyElementTypes[name] {
            return .elements(elementType)
        }
        return scope.propertyTypes[name].map(LocalBindingOrigin.concrete)
    }

    private func localBindingType(
        name: String, typeAnnotation: TypeSyntax?, initializerValue: ExprSyntax?,
        methodReturnTypes: [String: String], ambiguousMethodNames: Set<String>
    ) -> (name: String, origin: LocalBindingOrigin)? {
        if let typeAnnotation, let typeName = simpleIdentifierTypeName(from: typeAnnotation) {
            return (name, .concrete(typeName))
        }
        // `Type.staticMember` (no call parens, e.g. `ToolRegistry.standard`) — deferred via
        // `.propertyChain`, which resolves this shape project-wide through the post-merge pass.
        if let memberAccess = initializerValue?.as(MemberAccessExprSyntax.self),
           let base = memberAccess.base?.as(DeclReferenceExprSyntax.self),
           base.baseName.text.first?.isUppercase == true {
            return (name, .deferred(.propertyChain(
                headTypeName: base.baseName.text, hops: [memberAccess.declName.baseName.text])))
        }
        guard let call = initializerValue?.as(FunctionCallExprSyntax.self) else { return nil }
        if let type = constructedTypeName(call) {
            return (name, .concrete(type))
        }
        guard let methodName = calleeMethodName(call) else { return nil }
        if let returnType = methodReturnTypes[methodName] {
            return (name, .concrete(returnType))
        }
        // A genuinely ambiguous same-type overload has no single answer even post-merge — stays
        // dropped, not deferred, unlike the cross-file case below.
        guard !ambiguousMethodNames.contains(methodName) else { return nil }
        // A same-type call whose return type isn't provable in this file — most often because the
        // method is declared in a sibling extension file. Deferred to the post-merge pass.
        return (name, .deferred(.ownMethodReturn(methodName: methodName, remainingHops: [])))
    }

    /// The simple type name of `typeSyntax`, unwrapping `Optional`/`ImplicitlyUnwrappedOptional` sugar
    /// first. Deliberately narrower than `TypeReferenceExtractor`: a tuple/array/dictionary/function
    /// type is never a resolvable receiver, so those stay `nil` here even though `TypeReferenceExtractor`
    /// gives them a synthetic display name for other purposes (diagram type annotations).
    func simpleIdentifierTypeName(from typeSyntax: TypeSyntax) -> String? {
        if let optional = typeSyntax.as(OptionalTypeSyntax.self) {
            return simpleIdentifierTypeName(from: optional.wrappedType)
        }
        if let implicitlyUnwrapped = typeSyntax.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) {
            return simpleIdentifierTypeName(from: implicitlyUnwrapped.wrappedType)
        }
        return typeSyntax.as(IdentifierTypeSyntax.self)?.name.text
    }

    /// The bare method name of a `compute()` / `self.compute()` call expression's callee, or `nil` for
    /// any other shape — those are handled by their own resolution paths.
    func calleeMethodName(_ call: FunctionCallExprSyntax) -> String? {
        let callee = unwrappedCallee(call.calledExpression)
        if let declRef = callee.as(DeclReferenceExprSyntax.self), !isTypeName(declRef.baseName.text) {
            return declRef.baseName.text
        }
        if let memberAccess = callee.as(MemberAccessExprSyntax.self),
           memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == "self" {
            return memberAccess.declName.baseName.text
        }
        return nil
    }
}
