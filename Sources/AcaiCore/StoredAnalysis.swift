/// One analysis as references to stored fragments, enough to assemble it again without its sources.
public struct StoredAnalysis: Codable, Equatable, Sendable {
    static let currentFormatVersion = 1

    let formatVersion: Int
    /// The ``CodeArtifact/schemaVersion`` of its fragments.
    public let schemaVersion: Int
    let build: ToolBuild
    public let sourcePath: String
    public let sourceLanguage: CodeArtifact.SourceLanguage
    public let typeCount: Int
    public let fileCount: Int
    let recipe: AnalysisRecipe

    init(of artifact: CodeArtifact, from recipe: AnalysisRecipe, sourcePath: String, build: ToolBuild) {
        self.formatVersion = Self.currentFormatVersion
        self.schemaVersion = artifact.schemaVersion
        self.build = build
        self.sourcePath = sourcePath
        self.sourceLanguage = artifact.metadata.sourceLanguage
        self.typeCount = artifact.types.count
        self.fileCount = artifact.metadata.filePaths.count
        self.recipe = recipe
    }
}

/// Everything an analysis takes from discovery and parsing, with each parsed file replaced by its fragment.
struct AnalysisRecipe: Codable, Equatable, Sendable {
    struct Part: Codable, Equatable, Sendable {
        let language: CodeArtifact.SourceLanguage
        let fragments: [ContentDigest]
        let diagnostics: [ParseDiagnostic]
    }

    let parts: [Part]
    let discoveredRoots: [CodeArtifact.DiscoveredRoot]
    let diagnostics: [ParseDiagnostic]

    var fragments: [ContentDigest] { parts.flatMap(\.fragments) }
}
