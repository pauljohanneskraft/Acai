import Foundation

/// An analysis just made, with what it stored.
struct AnalysisRun {
    let artifact: CodeArtifact
    /// `nil` when the store does not hold every file.
    let stored: StoredAnalysis?
    private let store: FragmentStore?
    private let changedStore: Bool

    init(_ artifact: CodeArtifact, of project: ParsedProject, storedIn fragments: ProjectFragments?, isComplete: Bool) {
        self.artifact = artifact
        self.store = fragments?.store
        guard let fragments else {
            self.stored = nil
            self.changedStore = false
            return
        }
        self.stored = project.recipe.map {
            StoredAnalysis(of: artifact, from: $0, sourcePath: fragments.index.sourcePath, build: fragments.store.build)
        }
        self.changedStore = fragments.save(project.records, completeAnalysis: isComplete ? stored : nil)
    }

    func evictUnneededFragments() {
        guard let store, changedStore else { return }
        FragmentEviction(store: store).run()
    }
}

extension AnalysisService {
    /// Analyzes `rootURL` and keeps the result under `name`, exempt from eviction.
    public func storeAnalysis(
        named name: String,
        of rootURL: URL,
        allowedLanguages: [CodeArtifact.SourceLanguage],
        in store: FragmentStore = .standard
    ) async throws -> CodeArtifact {
        _ = try store.url(forName: name)
        let run = try await analysisRun(
            at: rootURL, allowedLanguages: allowedLanguages, reusing: AnalysisCache(store: store, for: rootURL))
        guard let stored = run.stored else {
            throw ValidationError("A file in \(rootURL.path) changed while it was analyzed. Run the command again.")
        }
        try store.write(stored, named: name)
        run.evictUnneededFragments()
        return run.artifact
    }

    /// Reads no source file; `nil` when a fragment is gone or unreadable. Throws ``UnregisteredLanguageError``.
    public func artifact(
        from stored: StoredAnalysis, in store: FragmentStore = .standard
    ) async throws -> CodeArtifact? {
        guard let fragments = await store.fragments(stored.recipe.fragments) else { return nil }
        try registry.validate(stored.recipe.parts.map(\.language) + fragments.map(\.metadata.sourceLanguage))
        var remaining = fragments[...]
        var project = ParsedProject(
            discoveredRoots: stored.recipe.discoveredRoots, diagnostics: stored.recipe.diagnostics)
        project.parts = stored.recipe.parts.map { part in
            defer { remaining = remaining.dropFirst(part.fragments.count) }
            return ParsedProject.Part(
                language: part.language, files: remaining.prefix(part.fragments.count).map { ParsedFile(artifact: $0) },
                diagnostics: part.diagnostics)
        }
        return assemble(project)
    }
}
