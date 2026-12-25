/// An artifact's types flattened and keyed by id and name, built once and shared by every pass that reads them.
public struct ArtifactIndex: Sendable {
    /// Every type including nested ones, pre-order, each copy's `nestedTypes` cleared.
    public private(set) var types: [TypeDeclaration]
    public let identity: TypeIdentityResolver
    /// The first type wins where several share an id.
    private let offsetByID: [String: Int]
    private let offsetsByUnqualifiedID: [String: [Int]]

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
    }

    public func type(id: String) -> TypeDeclaration? {
        offsetByID[id].map { types[$0] }
    }

    /// The declared type `name` resolves to; `nil` when it is ambiguous or external.
    public func type(named name: String) -> TypeDeclaration? {
        identity.resolvedID(for: name).flatMap { type(id: $0.value) }
    }

    /// Tries the module of the file the name is written in, unless `owner` nests such a type, then `owner`'s module.
    func canonicalName(
        for name: String, writtenAt location: SourceLocation?, in owner: TypeDeclaration, modules: ModuleMap
    ) -> String {
        let home = owner.idScope.module
        if let filePath = location?.filePath {
            let module = modules.module(forFilePath: filePath)
            if module != home, identity.moduleLocalID(for: "\(owner.unqualifiedID).\(name)", in: home) == nil,
               let local = topLevelID(named: name, in: module, visibleIn: filePath) {
                return local
            }
        }
        return identity.canonicalName(for: name, referencingModule: home)
    }

    /// The only type `filePath` can mean by a bare `name`: nested types and other files' private ones don't count.
    private func topLevelID(named name: String, in module: String, visibleIn filePath: String) -> String? {
        let visible = offsetsByUnqualifiedID[name, default: []].map { types[$0] }.filter {
            $0.idScope.module == module && (!$0.isFileScoped || $0.location?.filePath == filePath)
        }
        let ids = Set(visible.map(\.id))
        return ids.count == 1 ? ids.first : nil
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

private extension Array where Element == TypeDeclaration {
    func adoptingInheritedTypes(from flattened: inout ArraySlice<TypeDeclaration>) -> [TypeDeclaration] {
        map { type in
            var copy = type
            if let match = flattened.popFirst() { copy.inheritedTypes = match.inheritedTypes }
            copy.nestedTypes = type.nestedTypes.adoptingInheritedTypes(from: &flattened)
            return copy
        }
    }
}
