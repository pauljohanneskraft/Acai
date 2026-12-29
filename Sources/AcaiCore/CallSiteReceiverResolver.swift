/// Resolves deferred call-site receivers against the fully-merged project type graph.
struct CallSiteReceiverResolver {
    let index: ArtifactIndex

    /// `owningTypeID` is the type declaring the call site, `nil` for a freestanding function.
    func resolved(_ receiver: CallReceiver, owningTypeID: String?) -> CallReceiver {
        if case .unresolvedTypeName(let name) = receiver {
            // `name` may be a dotted path, while `.type` takes the simple name.
            return index.type(named: name).map { .type($0.name) } ?? receiver
        }
        guard let chain = receiver.deferredChain,
              let typeName = typeName(endOf: chain, owner: owningTypeID.flatMap(index.type(id:)))
        else { return receiver }
        return .type(typeName)
    }

    private func typeName(endOf chain: MemberChain, owner: TypeDeclaration?) -> String? {
        let root = chain.rootTypeName.map { Position.value(TypeReference(name: $0)) } ?? owner.map(Position.declaration)
        let end = chain.steps.reduce(root) { position, step in
            position.flatMap { self.position(after: step, from: $0) }
        }
        guard case .value(let type) = end, index.type(named: type.name) != nil else { return nil }
        return type.name
    }

    private func position(after step: MemberChain.Step, from position: Position) -> Position? {
        switch (step, position) {
        case (.property(let name), _):
            return memberType(.property, named: name, at: position).map(Position.value)
        case (.call(let name), _):
            return memberType(.method, named: name, at: position).map(Position.value)
        case (.tupleElement(let offset), .value(let type)):
            guard type.name.hasPrefix("("), type.genericArguments.indices.contains(offset) else { return nil }
            return .value(type.genericArguments[offset])
        case (.element, .value(let type)):
            guard type.isArray, !type.isOptional else { return nil }
            return type.genericArguments.first.map(Position.value)
        case (.unwrapped, .value(var type)):
            type.isOptional = false
            return .value(type)
        case (.unwrapped, .declaration):
            return position
        case (.tupleElement, .declaration), (.element, .declaration):
            return nil
        }
    }

    /// The nearest declaration in `type` or its supertypes decides.
    private func memberType(_ kind: MemberKind, named name: String, at position: Position) -> TypeReference? {
        guard let type = declaration(at: position) else { return nil }
        var visited: Set<String> = [type.id]
        var level = [type]
        while !level.isEmpty {
            let declared = level.flatMap { type in
                type.members.filter { $0.kind == kind && $0.name == name }.map { $0.type(declaredIn: type) }
            }
            if !declared.isEmpty { return agreedType(of: declared) }
            level = level.flatMap(\.inheritedTypes)
                .compactMap { index.type(named: $0.name) }
                .filter { visited.insert($0.id).inserted }
        }
        return nil
    }

    /// Overloads may differ only in whether they return an optional, and then the type is one.
    private func agreedType(of overloads: [TypeReference?]) -> TypeReference? {
        let types = overloads.compactMap { $0 }
        guard types.count == overloads.count, var agreed = types.first else { return nil }
        agreed.isOptional = types.contains(where: \.isOptional)
        let matches = types.allSatisfy { type in
            var type = type
            type.isOptional = agreed.isOptional
            return type == agreed
        }
        return matches ? agreed : nil
    }

    private func declaration(at position: Position) -> TypeDeclaration? {
        switch position {
        case .declaration(let type):
            return type
        case .value(let type):
            return index.type(named: type.name)
        }
    }

    private enum Position {
        case declaration(TypeDeclaration)
        case value(TypeReference)
    }
}

private extension Member {
    func type(declaredIn declaration: TypeDeclaration) -> TypeReference? {
        let parameters = declaration.genericParameters + declaration.associatedTypes + genericParameters
        return type?.erasing(Set(parameters.map(\.name)))
    }
}

private extension TypeReference {
    /// Leaves generic parameters nameless, since a project type may share a parameter's name.
    func erasing(_ parameterNames: Set<String>) -> TypeReference {
        var copy = self
        copy.name = parameterNames.contains(name) ? "" : name
        copy.genericArguments = genericArguments.map { $0.erasing(parameterNames) }
        return copy
    }
}
