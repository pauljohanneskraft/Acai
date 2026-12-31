/// The place a type name is written, which decides what the name can mean there.
struct ReferenceSite: Sendable {
    let scope: TypeIDScope
    /// The innermost type enclosing the name; `nil` outside every type.
    let enclosingTypeID: String?
    /// `nil` while the rest of the project isn't known.
    let modules: ModuleMap?
}

extension ArtifactIndex {
    /// Where a member of `owner` declared in `filePath`, possibly by an extension in another module, names a type.
    func site(in owner: TypeDeclaration, filePath: String?, modules: ModuleMap?) -> ReferenceSite {
        ReferenceSite(
            scope: owner.scope(ofFile: filePath, modules: modules), enclosingTypeID: owner.id, modules: modules)
    }

    /// A supertype is named outside the type's own body, so its nested types don't count.
    func supertypeSite(of owner: TypeDeclaration, filePath: String?, modules: ModuleMap?) -> ReferenceSite {
        ReferenceSite(
            scope: owner.scope(ofFile: filePath, modules: modules), enclosingTypeID: enclosingTypeID(of: owner.id),
            modules: modules)
    }

    /// The target of an edge whose source is already an id; without such a source only a project-wide match counts.
    func resolveTarget(of edge: Relationship, modules: ModuleMap?) -> ResolvedTypeIdentity {
        guard let owner = type(id: edge.source) else { return identity.resolve(edge.target) }
        let site = edge.namesSupertype
            ? supertypeSite(of: owner, filePath: edge.origin, modules: modules)
            : site(in: owner, filePath: edge.origin, modules: modules)
        return resolveEndpoint(edge.target, at: site)
    }
}

private extension TypeDeclaration {
    func scope(ofFile filePath: String?, modules: ModuleMap?) -> TypeIDScope {
        let home = idScope
        guard let filePath, filePath != home.filePath else { return home }
        let module = modules?.module(forFilePath: filePath)
            ?? ModuleResolver.standard.productName(forFilePath: filePath)
        return TypeIDScope(filePath: filePath, module: module)
    }
}

/// The files that declare each supertype of each type, which may be an extension's.
struct SupertypeOrigins {
    private struct Reference: Hashable {
        let typeID: String
        let name: String
    }

    private var filePaths: [Reference: [String?]] = [:]

    init(relationships: [Relationship]) {
        for edge in relationships where edge.namesSupertype {
            let declaring = (edge.origin == nil ? [nil] : []) + edge.origins.map { Optional($0.filePath) }
            let reference = Reference(typeID: edge.source, name: edge.target)
            filePaths[reference] = (filePaths[reference, default: []] + declaring).uniqued()
        }
    }

    /// `nil` stands for the type's own file.
    func filePaths(naming name: String, of typeID: String) -> [String?] {
        filePaths[Reference(typeID: typeID, name: name)] ?? [nil]
    }
}

private extension Relationship {
    var namesSupertype: Bool { kind == .inheritance || kind == .conformance }
}
