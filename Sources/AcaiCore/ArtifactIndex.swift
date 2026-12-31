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

    /// Rewrites each `inheritedTypes[].name` to its canonical id where one is known, each named where it is written.
    mutating func resolveInheritedTypeNames(
        modules: ModuleMap, addedByExtensions: [String: ExtensionSupertypes] = [:],
        reporting reporter: inout AmbiguityReporter
    ) {
        for index in types.indices where !types[index].inheritedTypes.isEmpty {
            let type = types[index]
            let added = offsetByID[type.id] == index ? addedByExtensions[type.id] : nil
            let site = supertypeSite(of: type, filePath: nil, modules: modules)
            var resolved = type.inheritedTypes.prefix(added?.declaredCount ?? .max).map { reference in
                let identity = resolveEndpoint(reference.name, at: site)
                if case .ambiguous(let name) = identity {
                    reporter.recordSupertype(name, of: type)
                }
                return reference.named(identity.canonicalName)
            }
            for (reference, filePath) in added?.references ?? [] {
                let site = supertypeSite(of: type, filePath: filePath, modules: modules)
                let name = resolveEndpoint(reference.name, at: site).canonicalName
                if !resolved.contains(where: { $0.name == name }) { resolved.append(reference.named(name)) }
            }
            types[index].inheritedTypes = resolved
        }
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
