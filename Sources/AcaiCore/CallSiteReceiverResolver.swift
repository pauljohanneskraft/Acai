/// Resolves deferred call-site receivers against the fully-merged project type graph.
struct CallSiteReceiverResolver {
    let index: ArtifactIndex

    func resolvingReceivers(of type: TypeDeclaration) -> TypeDeclaration {
        var copy = type
        copy.members = type.members.map { resolvingReceivers(of: $0, owningTypeID: type.id) }
        copy.nestedTypes = type.nestedTypes.map(resolvingReceivers)
        return copy
    }

    /// `owningTypeID` is the type declaring `member`, `nil` for a freestanding function.
    func resolvingReceivers(of member: Member, owningTypeID: String?) -> Member {
        var copy = member
        for offset in copy.callSites.indices {
            copy.callSites[offset].receiver = resolved(
                member.callSites[offset].receiver, in: member, owningTypeID: owningTypeID)
        }
        return copy
    }

    private func resolved(_ receiver: CallReceiver, in caller: Member, owningTypeID: String?) -> CallReceiver {
        if case .unresolvedTypeName(let name) = receiver {
            // `name` may be a dotted path, while `.type` takes the simple name.
            return index.type(named: name).map { .type($0.name) } ?? receiver
        }
        guard let chain = receiver.deferredChain,
              let typeName = typeName(endOf: chain, in: caller, owner: owningTypeID.flatMap(index.type(id:)))
        else { return receiver }
        return .type(typeName)
    }

    private func typeName(endOf chain: MemberChain, in caller: Member, owner: TypeDeclaration?) -> String? {
        if let name = chain.rootTypeName, isShadowed(name, in: caller, of: owner) { return nil }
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

    /// The nearest declaration in the type or its supertypes decides.
    private func memberType(_ kind: MemberKind, named name: String, at position: Position) -> TypeReference? {
        guard let type = declaration(at: position) else { return nil }
        for level in inheritanceLevels(from: type) {
            let declared = level.flatMap { type in
                type.members.filter { $0.kind == kind && $0.name == name }.map { self.type(of: $0, declaredIn: type) }
            }
            if !declared.isEmpty { return agreedType(of: declared) }
        }
        return nil
    }

    /// `type`, then its direct supertypes, then theirs.
    private func inheritanceLevels(from type: TypeDeclaration) -> [[TypeDeclaration]] {
        var visited: Set<String> = [type.id]
        return Array(sequence(first: [type]) { level in
            let next = level.flatMap(\.inheritedTypes)
                .compactMap { index.type(named: $0.name) }
                .filter { visited.insert($0.id).inserted }
            return next.isEmpty ? nil : next
        })
    }

    /// Nameless wherever the declaration's own scope gives the name another meaning than the project does.
    private func type(of member: Member, declaredIn declaration: TypeDeclaration) -> TypeReference? {
        member.type?.erasingNames { isShadowed($0, in: member, of: declaration) }
    }

    private func isShadowed(_ name: String, in member: Member, of owner: TypeDeclaration?) -> Bool {
        member.genericParameters.contains { $0.name == name } || owner.map { isShadowed(name, in: $0) } ?? false
    }

    private func isShadowed(_ name: String, in declaration: TypeDeclaration) -> Bool {
        guard let projectType = index.type(named: name) else { return false }
        let head = name.prefix { $0 != "." }
        for scope in sequence(first: declaration, next: index.enclosingType(of:)) {
            if scope.genericParameters.contains(where: { $0.name == head }) { return true }
            for type in inheritanceLevels(from: scope).joined() {
                if let nested = index.nestedTypes(ofID: type.id).first(where: { $0.name == head }) {
                    return nested.id != projectType.id
                }
                if type.associatedTypes.contains(where: { $0.name == head }) { return true }
            }
        }
        return false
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

private extension TypeReference {
    func erasingNames(where isErased: (String) -> Bool) -> TypeReference {
        var copy = self
        copy.name = isErased(name) ? "" : name
        copy.genericArguments = genericArguments.map { $0.erasingNames(where: isErased) }
        return copy
    }
}
