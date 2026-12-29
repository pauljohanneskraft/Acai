/// A source tree's files, parsed but not yet enriched.
struct ParsedProject: Sendable {
    /// The files of one language's parser.
    struct Part: Sendable {
        let language: CodeArtifact.SourceLanguage
        let files: [ParsedFile]
        let diagnostics: [ParseDiagnostic]
    }

    var parts: [Part] = []
    let discoveredRoots: [CodeArtifact.DiscoveredRoot]
    let diagnostics: [ParseDiagnostic]
    /// Whether the caller's own file filter rejected any file.
    var leftOutFiles = false

    init(discoveredRoots: [CodeArtifact.DiscoveredRoot], diagnostics: [ParseDiagnostic]) {
        self.discoveredRoots = discoveredRoots
        self.diagnostics = diagnostics
    }
}

extension ParsedProject {
    /// `nil` when a file has no fragment to refer to.
    var recipe: AnalysisRecipe? {
        var recipeParts: [AnalysisRecipe.Part] = []
        for part in parts {
            let fragments = part.files.compactMap { $0.record?.file.fragment }
            guard fragments.count == part.files.count else { return nil }
            recipeParts.append(AnalysisRecipe.Part(
                language: part.language, fragments: fragments, diagnostics: part.diagnostics))
        }
        return AnalysisRecipe(parts: recipeParts, discoveredRoots: discoveredRoots, diagnostics: diagnostics)
    }

    /// By the parsing language's raw value, then by path, as ``ProjectIndex`` keeps them.
    var records: [String: [String: ProjectIndex.File]] {
        parts.reduce(into: [:]) { records, part in
            for record in part.files.compactMap(\.record) {
                records[part.language.rawValue, default: [:]][record.path] = record.file
            }
        }
    }
}
