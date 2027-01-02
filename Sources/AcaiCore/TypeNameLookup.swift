/// Finds the declared type a name means at a ``ReferenceSite``; only its own module can offer a nested type.
struct TypeNameLookup: Sendable {
    private struct Declaration {
        let id: String
        let simpleName: String
        let unqualifiedID: String
        let scope: TypeIDScope
        let accessLevel: AccessLevel
        /// The lowest rank among the type and the types around it.
        let visibilityRank: Int
        let enclosingTypeID: String?
    }

    private var declarations: [Declaration] = []
    private var offsetByID: [String: Int] = [:]
    private var offsetsByName: [String: [Int]] = [:]
    private var nestedOffsetsByOwnerID: [String: [String: [Int]]] = [:]

    init(types: [TypeDeclaration]) {
        for type in types { register(type, in: nil) }
    }

    private mutating func register(_ type: TypeDeclaration, in parent: Declaration?) {
        let offset = declarations.count
        let owner = parent ?? declaredOwner(ofID: type.id)
        let simpleName = type.name.components(separatedBy: ".").last ?? type.name
        let declaration = Declaration(
            id: type.id,
            simpleName: simpleName,
            // A nested type can sit in another module than its owner, whose module its id then starts with.
            unqualifiedID: owner.map { "\($0.unqualifiedID).\(simpleName)" } ?? type.unqualifiedID,
            scope: type.idScope,
            accessLevel: type.accessLevel,
            visibilityRank: min(type.accessLevel.visibilityRank, owner?.visibilityRank ?? .max),
            enclosingTypeID: owner?.id)
        declarations.append(declaration)
        if offsetByID[type.id] == nil { offsetByID[type.id] = offset }
        if type.kind != .extension {
            for name in Set([declaration.simpleName, declaration.unqualifiedID]) {
                offsetsByName[name, default: []].append(offset)
            }
        }
        if let owner { nestedOffsetsByOwnerID[owner.id, default: [:]][simpleName, default: []].append(offset) }
        for nested in type.nestedTypes { register(nested, in: declaration) }
    }

    /// Finds the owner of a nested type in an already flattened list, where only its id still tells.
    private func declaredOwner(ofID id: String) -> Declaration? {
        id.lastIndex(of: ".").flatMap { offsetByID[String(id[..<$0])] }.map { declarations[$0] }
    }

    func enclosingTypeID(of id: String) -> String? {
        offsetByID[id].flatMap { declarations[$0].enclosingTypeID }
    }

    /// `supertypes` gives the names a type inherits from, by its id.
    func resolve(
        _ name: String, at site: ReferenceSite, supertypes: (String) -> [String]
    ) -> ResolvedTypeIdentity {
        if let id = enclosedID(named: name, at: site, supertypes: supertypes) { return .resolved(TypeID(id)) }
        let ids = candidates(named: name, at: site)
        if ids.count == 1, let id = ids.first { return .resolved(TypeID(id)) }
        guard ids.isEmpty else { return .ambiguous(name) }
        return offsetByID[name] == nil ? .external(name) : .resolved(TypeID(name))
    }

    // MARK: - Enclosing types

    private func enclosedID(
        named name: String, at site: ReferenceSite, supertypes: (String) -> [String]
    ) -> String? {
        guard var owner = site.enclosingTypeID else { return nil }
        let path = name.split(separator: ".").map(String.init)
        while true {
            if let id = nestedID(at: path[...], in: owner, from: site, supertypes: supertypes)
                ?? ownID(at: path[...], of: owner, from: site) {
                return id
            }
            guard let next = enclosingTypeID(of: owner) else { return nil }
            owner = next
        }
    }

    private func ownID(at path: ArraySlice<String>, of ownerID: String, from site: ReferenceSite) -> String? {
        guard let offset = offsetByID[ownerID], declarations[offset].simpleName == path.first else { return nil }
        return descend(path.dropFirst(), from: ownerID, site: site)
    }

    /// The nearest level of `ownerID` and its supertypes that declares the path wins.
    private func nestedID(
        at path: ArraySlice<String>, in ownerID: String, from site: ReferenceSite, supertypes: (String) -> [String]
    ) -> String? {
        var visited: Set<String> = [ownerID]
        var level = [ownerID]
        while !level.isEmpty {
            for id in level {
                if let nested = descend(path, from: id, site: site) { return nested }
            }
            level = level.flatMap(supertypes).filter { visited.insert($0).inserted }
        }
        return nil
    }

    private func descend(_ path: ArraySlice<String>, from ownerID: String, site: ReferenceSite) -> String? {
        path.reduce(Optional(ownerID)) { parent, name in
            parent.flatMap { parent in
                let ids = Set((nestedOffsetsByOwnerID[parent]?[name] ?? []).map { declarations[$0] }
                    .filter { $0.accessLevel == .protected || isVisible($0, from: site) }
                    .map(\.id))
                return ids.count == 1 ? ids.first : nil
            }
        }
    }

    // MARK: - File, module and other modules

    /// The ids `name` can mean in the nearest scope that declares it.
    private func candidates(named name: String, at site: ReferenceSite) -> Set<String> {
        let declared = offsetsByName[name, default: []].map { declarations[$0] }
        let nameable = declared.filter {
            ($0.enclosingTypeID == nil || $0.unqualifiedID == name) && isVisible($0, from: site)
        }
        let scopes: [[Declaration]] = [
            nameable.filter { $0.scope.filePath == site.scope.filePath },
            nameable.filter { $0.scope.module == site.scope.module },
            nameable.filter { site.modules?.canName($0.scope, from: site.scope) ?? true }
        ] + (site.modules == nil ? [] : [
            // Languages differ in what else a module's files can name, such as another file's private type.
            declared.filter { $0.scope.filePath == site.scope.filePath },
            declared.filter { $0.scope.module == site.scope.module }
        ])
        return Set(scopes.first { !$0.isEmpty }?.map(\.id) ?? [])
    }

    private func isVisible(_ declaration: Declaration, from site: ReferenceSite) -> Bool {
        if declaration.scope.filePath == site.scope.filePath { return true }
        guard declaration.visibilityRank > AccessLevel.filePrivate.visibilityRank else { return false }
        return declaration.scope.module == site.scope.module
            || declaration.visibilityRank > AccessLevel.internal.visibilityRank
            || site.modules?.mayShareModule(declaration.scope.filePath, site.scope.filePath) ?? false
    }
}
