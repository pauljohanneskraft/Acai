/// The place a type name is written, which decides what the name can mean there.
struct ReferenceSite: Sendable {
    let scope: TypeIDScope
    /// The innermost type enclosing the name; `nil` outside every type.
    let enclosingTypeID: String?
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

    /// The supertypes of `type`, as ids where they are declared.
    public func canonicalSupertypeNames(of type: TypeDeclaration) -> [String] {
        let site = supertypeSite(of: type, filePath: nil, modules: nil)
        return type.inheritedTypes.map { resolveEndpoint($0.name, at: site).canonicalName }
    }

    /// The target of an edge whose source is already an id; without such a source only a project-wide match counts.
    func resolveTarget(of edge: Relationship, modules: ModuleMap?) -> ResolvedTypeIdentity {
        guard let owner = type(id: edge.source) else { return identity.resolve(edge.target) }
        let namesSupertype = edge.kind == .inheritance || edge.kind == .conformance
        let site = namesSupertype
            ? supertypeSite(of: owner, filePath: edge.origin, modules: modules)
            : site(in: owner, filePath: edge.origin, modules: modules)
        return resolveEndpoint(edge.target, at: site)
    }
}

private extension TypeDeclaration {
    func scope(ofFile filePath: String?, modules: ModuleMap?) -> TypeIDScope {
        let home = idScope
        guard let filePath, filePath != home.filePath, let modules else { return home }
        return TypeIDScope(filePath: filePath, module: modules.module(forFilePath: filePath))
    }
}
