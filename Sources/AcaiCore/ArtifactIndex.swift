/// An artifact's types flattened and keyed by id and name, built once and shared by every pass that reads them.
public struct ArtifactIndex: Sendable {
    /// Every type including nested ones, pre-order, each copy's `nestedTypes` cleared.
    public private(set) var types: [TypeDeclaration]
    public let identity: TypeIdentityResolver
    /// The first type wins where several share an id.
    private let offsetByID: [String: Int]
    private let offsetsByUnqualifiedID: [String: [Int]]
    private let nestedOffsetsByOwnerID: [String: [Int]]

    public init(types: [TypeDeclaration]) {
        self.init(types: types, counting: nil)
    }

    init(types: [TypeDeclaration], counting counter: TypeFlattenCounter?) {
        let flattened = types.flattenedTree(counting: counter)
        self.types = flattened
        identity = TypeIdentityResolver(types: flattened)
        offsetByID = Dictionary(
            flattened.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        offsetsByUnqualifiedID = Dictionary(grouping: flattened.indices) { flattened[$0].unqualifiedID }
        var nestedOffsets: [String: [Int]] = [:]
        var offset = 0
        types.recordNestedOffsets(into: &nestedOffsets, from: &offset)
        nestedOffsetsByOwnerID = nestedOffsets
    }

    public func type(id: String) -> TypeDeclaration? {
        offsetByID[id].map { types[$0] }
    }

    /// The declared type `name` resolves to; `nil` when it is ambiguous or external.
    public func type(named name: String) -> TypeDeclaration? {
        identity.resolvedID(for: name).flatMap { type(id: $0.value) }
    }

    func nestedTypes(ofID ownerID: String) -> [TypeDeclaration] {
        nestedOffsetsByOwnerID[ownerID, default: []].map { types[$0] }
    }

    func enclosingType(of type: TypeDeclaration) -> TypeDeclaration? {
        type.id.lastIndex(of: ".").flatMap { self.type(id: String(type.id[..<$0])) }
    }

    /// In another module than `owner`'s: a type nested in `owner` or its supertypes, else a top-level one there.
    func canonicalName(
        for name: String, writtenAt location: SourceLocation?, in owner: TypeDeclaration, modules: ModuleMap
    ) -> String {
        let home = owner.idScope.module
        if let filePath = location?.filePath {
            let scope = TypeIDScope(filePath: filePath, module: modules.module(forFilePath: filePath))
            if scope.module != home, let id = nestedID(named: name, in: owner.id, visibleFrom: scope)
                ?? topLevelID(named: name, visibleFrom: scope) {
                return id
            }
        }
        return identity.canonicalName(for: name, referencingModule: home)
    }

    private func nestedID(named name: String, in ownerID: String, visibleFrom scope: TypeIDScope) -> String? {
        let path = name.split(separator: ".").map(String.init)
        guard let head = path.first else { return nil }
        var visited: Set<String> = [ownerID]
        var level = [ownerID]
        while !level.isEmpty {
            for id in level {
                let first = nestedID(named: head, directlyIn: id, visibleFrom: scope)
                let nested = path.dropFirst().reduce(first) { parent, component in
                    parent.flatMap { nestedID(named: component, directlyIn: $0, visibleFrom: scope) }
                }
                if let nested { return nested }
            }
            level = level.flatMap { type(id: $0)?.inheritedTypes ?? [] }.map(\.name)
                .filter { visited.insert($0).inserted }
        }
        return nil
    }

    private func nestedID(named name: String, directlyIn ownerID: String, visibleFrom scope: TypeIDScope) -> String? {
        let visible = nestedTypes(ofID: ownerID)
            .filter { $0.name == name && $0.isVisible(from: scope) }
        return visible.soleID
    }

    /// The only type a bare `name` can mean there: nested types and other files' private ones don't count.
    private func topLevelID(named name: String, visibleFrom scope: TypeIDScope) -> String? {
        let visible = offsetsByUnqualifiedID[name, default: []].map { types[$0] }
            .filter { $0.idScope.module == scope.module && $0.isVisible(from: scope) }
        return visible.soleID
    }

    /// Rewrites each `inheritedTypes[].name` to its canonical id where one is known.
    mutating func resolveInheritedTypeNames(reporting reporter: inout AmbiguityReporter) {
        for index in types.indices where !types[index].inheritedTypes.isEmpty {
            let type = types[index]
            let module = type.idScope.module
            types[index].inheritedTypes = type.inheritedTypes.map { reference in
                var resolved = reference
                let identity = identity.resolve(reference.name, referencingModule: module)
                resolved.name = identity.canonicalName
                if case .ambiguous(let name) = identity {
                    reporter.recordSupertype(name, of: type)
                }
                return resolved
            }
        }
    }

    /// `tree`, which this index was built from, with the index's `inheritedTypes`.
    func applyingInheritedTypes(to tree: [TypeDeclaration]) -> [TypeDeclaration] {
        var remaining = types[...]
        return tree.adoptingInheritedTypes(from: &remaining)
    }
}

private extension TypeDeclaration {
    func isVisible(from scope: TypeIDScope) -> Bool {
        if location?.filePath == scope.filePath { return true }
        guard !isFileScoped else { return false }
        return idScope.module == scope.module || accessLevel.visibilityRank > AccessLevel.internal.visibilityRank
    }
}

private extension Array where Element == TypeDeclaration {
    var soleID: String? {
        let ids = Set(map(\.id))
        return ids.count == 1 ? ids.first : nil
    }

    /// `offset` counts the types in the order they are flattened.
    func recordNestedOffsets(into offsets: inout [String: [Int]], from offset: inout Int) {
        for type in self {
            offset += 1
            for nested in type.nestedTypes {
                offsets[type.id, default: []].append(offset)
                [nested].recordNestedOffsets(into: &offsets, from: &offset)
            }
        }
    }

    func adoptingInheritedTypes(from flattened: inout ArraySlice<TypeDeclaration>) -> [TypeDeclaration] {
        map { type in
            var copy = type
            if let match = flattened.popFirst() { copy.inheritedTypes = match.inheritedTypes }
            copy.nestedTypes = type.nestedTypes.adoptingInheritedTypes(from: &flattened)
            return copy
        }
    }
}
