/// An artifact's types flattened and keyed by id and name, built once and shared by every pass that reads them.
public struct ArtifactIndex: Sendable {
    /// Every type including nested ones, pre-order, each copy's `nestedTypes` cleared.
    public private(set) var types: [TypeDeclaration]
    public let identity: TypeIdentityResolver
    /// The first type wins where several share an id.
    private let offsetByID: [String: Int]
    private let names: TypeNameLookup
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
        names = TypeNameLookup(types: types)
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

    /// What `name`, spelled as source code spells it, means at `site`.
    func resolve(_ name: String, at site: ReferenceSite) -> ResolvedTypeIdentity {
        names.resolve(name, at: site) { id in
            offsetByID[id].map { types[$0].inheritedTypes.map(\.name) } ?? []
        }
    }

    /// Like ``resolve(_:at:)`` for a name an earlier pass may have turned into an id.
    func resolveEndpoint(_ name: String, at site: ReferenceSite) -> ResolvedTypeIdentity {
        offsetByID[name] == nil ? resolve(name, at: site) : .resolved(TypeID(name))
    }

    func enclosingTypeID(of id: String) -> String? {
        names.enclosingTypeID(of: id)
    }

    /// Rewrites each `inheritedTypes[].name` to its canonical id where one is known; returns the ambiguous names.
    mutating func resolveInheritedTypeNames(
        modules: ModuleMap?, relationships: [Relationship]
    ) -> [(name: String, type: TypeDeclaration)] {
        let origins = SupertypeOrigins(relationships: relationships)
        var ambiguous: [(offset: Int, name: String)] = []
        for offset in offsetsFromOutermost where !types[offset].inheritedTypes.isEmpty {
            let type = types[offset]
            var resolved: [TypeReference] = []
            for reference in type.inheritedTypes {
                for filePath in origins.filePaths(naming: reference.name, of: type.id) {
                    let site = supertypeSite(of: type, filePath: filePath, modules: modules)
                    let identity = resolveEndpoint(reference.name, at: site)
                    if case .ambiguous(let name) = identity { ambiguous.append((offset, name)) }
                    let named = reference.named(identity.canonicalName)
                    if !resolved.contains(named) { resolved.append(named) }
                }
            }
            types[offset].inheritedTypes = resolved
        }
        return ambiguous.sorted { $0.offset < $1.offset }.map { ($0.name, types[$0.offset]) }
    }

    /// A nested type can name its supertype through what the types around it inherit, so those come first.
    private var offsetsFromOutermost: [Int] {
        let depths = types.map { type in
            sequence(first: type.id) { self.enclosingTypeID(of: $0) }.reduce(0) { depth, _ in depth + 1 }
        }
        return types.indices.sorted { (depths[$0], $0) < (depths[$1], $1) }
    }

    /// The types with each supertype `artifact`, which this index describes, declares named by its id.
    public func typesNamingSupertypesByID(in artifact: CodeArtifact) -> [TypeDeclaration] {
        var copy = self
        _ = copy.resolveInheritedTypeNames(
            modules: ModuleMap(artifact: artifact), relationships: artifact.relationships)
        return copy.types
    }

    /// `tree`, which this index was built from, with the index's `inheritedTypes`.
    func applyingInheritedTypes(to tree: [TypeDeclaration]) -> [TypeDeclaration] {
        var remaining = types[...]
        return tree.adoptingInheritedTypes(from: &remaining)
    }
}

private extension Array where Element == TypeDeclaration {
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

private extension TypeReference {
    func named(_ name: String) -> TypeReference {
        var copy = self
        copy.name = name
        return copy
    }
}
