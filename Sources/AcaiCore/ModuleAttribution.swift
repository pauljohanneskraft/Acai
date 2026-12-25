/// Resolves which build module each end of a relationship edge belongs to.
///
/// Honours an edge's `origins` provenance: an edge inferred from an extension declared in a
/// different module than the type it extends originates in the extension's file, so its source
/// module is the extension's — not the extended type's home module. Without this, cross-module
/// extensions manufacture phantom upward dependencies and false module cycles. The target module
/// is always the referenced type's home module.
///
/// Shared by the metrics engine and the quality evaluator so both agree on the same module graph.
public struct ModuleAttribution: Sendable {
    private let modules: ModuleMap
    private let idToModule: [String: String]

    /// - Parameter modules: resolves an edge's origin paths to its module.
    /// - Parameter idToModule: each in-codebase type id mapped to its declaring module. Edge
    ///   endpoints not in the map are external and resolve to `nil`.
    public init(modules: ModuleMap, idToModule: [String: String]) {
        self.modules = modules
        self.idToModule = idToModule
    }

    /// The modules `edge` is declared from, each with the first file there that declares it (`nil` when
    /// the edge has no origin). An edge several modules declare is a dependency of every one of them.
    public func sources(of edge: Relationship) -> [(module: String, filePath: String?)] {
        var sources: [(module: String, filePath: String?)] = []
        if edge.origin == nil, let home = idToModule[edge.source] { sources.append((home, nil)) }
        sources += edge.origins.map { (modules.module(forFilePath: $0.filePath), $0.filePath) }
        return sources.removingDuplicates { $0.module }
    }

    public func targetModule(of edge: Relationship) -> String? {
        idToModule[edge.target]
    }
}
