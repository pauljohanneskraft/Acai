import Foundation

// MARK: - Source Collection

/// What every spec's file collection shares within one analysis.
private struct SourceCollection {
    let rootURL: URL
    let index: SourceFileIndex
    let gitignore: GitignoreFilter?
}

// MARK: - Analysis Service

/// Language-agnostic by construction: it holds whatever parsers and project-discovery strategy it
/// is given and knows nothing about any specific language. The standard, batteries-included set of
/// languages is assembled in the composition root (`AcaiLibrary`) as `AnalysisService.standard`.
public struct AnalysisService: Sendable {

    // MARK: - Properties

    public let parsers: [any CodeParser]

    public let projectDiscovery: ProjectDiscovery

    var sharedParses: SharedParses?

    /// Caps how many files a spec parses at once. `nil` (the default) derives the cap from
    /// `ProcessInfo.processInfo.activeProcessorCount`; exposed so tests can force strictly serial
    /// parsing (`1`) for deterministic cancellation/ordering assertions.
    public let fileParsingConcurrencyLimit: Int?

    public let typeFlattenCounter: TypeFlattenCounter?

    /// Per-file byte ceiling; a larger file is skipped with a `.skipped` diagnostic rather than
    /// read whole. Defaults to ``AcaiConstants/maximumSourceFileBytes``.
    public let maximumSourceFileBytes: Int

    /// Counts the directories one analysis lists from disk.
    public let directoryEnumerationCounter: OperationCounter?

    public let mergeElementCounter: MergeElementCounter?

    public var registry: LanguageRegistry { LanguageRegistry(parsers: parsers) }

    /// Every registered language's build-output/dependency directories plus the universal VCS one —
    /// the set both source collection and the `.gitignore` walk skip.
    private var excludedDirectories: Set<String> {
        registry.excludedDirectories.union(AcaiConstants.standard.defaultExcludedSourceDirectories)
    }

    // MARK: - Initialisation

    /// Creates a service from an explicit parser set and discovery strategy. When `projectDiscovery`
    /// is omitted, only the parser-driven `FallbackDetector` is used (no build-system detection); the
    /// composition root supplies the concrete detectors.
    public init(
        parsers: [any CodeParser],
        projectDiscovery: ProjectDiscovery? = nil,
        typeFlattenCounter: TypeFlattenCounter? = nil,
        fileParsingConcurrencyLimit: Int? = nil,
        maximumSourceFileBytes: Int = AcaiConstants.standard.maximumSourceFileBytes,
        directoryEnumerationCounter: OperationCounter? = nil,
        mergeElementCounter: MergeElementCounter? = nil
    ) {
        self.parsers = parsers
        self.typeFlattenCounter = typeFlattenCounter
        self.projectDiscovery = projectDiscovery ?? ProjectDiscovery(
            detectors: [],
            fallback: FallbackDetector(parsers: parsers),
            excludedDirectories: LanguageRegistry(parsers: parsers).excludedDirectories
        )
        self.fileParsingConcurrencyLimit = fileParsingConcurrencyLimit
        self.maximumSourceFileBytes = maximumSourceFileBytes
        self.directoryEnumerationCounter = directoryEnumerationCounter
        self.mergeElementCounter = mergeElementCounter
    }

    // MARK: - Parser Registry

    /// Returning `nil` rather than silently substituting a parser surfaces the bug of a language
    /// reaching analysis without being wired into ``parsers`` (a trap when adding a language)
    /// instead of masking it as mis-parsed by the wrong language.
    public func parser(for language: CodeArtifact.SourceLanguage) -> (any CodeParser)? {
        parsers.first { $0.language == language }
    }

    // MARK: - Source Tree State

    /// Changes only with files an analysis by this service could read, or with the project layout it discovers.
    public func sourceTreeFingerprint(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> CodeStateFingerprint {
        sourceTreeState(of: directory, allowedLanguages: allowedLanguages).fingerprint
    }

    public func sourceTreeState(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> SourceTreeState {
        let reads = DirectoryReadCache()
        let specs = projectDiscovery.discoverSourceSpecs(
            in: directory, requestedLanguages: allowedLanguages, reading: reads)
        let fingerprint = SourceTreeFingerprint(
            directory: directory, excludingDirectories: excludedDirectories, sourceSpecs: specs
        ).compute(reading: reads)
        return SourceTreeState(
            fingerprint: fingerprint, readsOutsideDirectory: reads.hasReadOutside(directory))
    }

    // MARK: - Project Analysis

    /// `includingFile` is an optional caller-supplied predicate over each candidate file's path
    /// (relative to `rootURL`), checked before a file is read/parsed — the hook a caller-owned
    /// allow/blocklist (e.g. `AcaiApp`'s per-codebase file filter) plugs into. Defaults to including
    /// everything. Kept as a plain path-string predicate so this stays language-agnostic.
    ///
    /// `respectingGitignore` composes the project's own `.gitignore` rules into that same predicate,
    /// so a file the repository ignores is not analyzed. Pass `false` to analyze a tree exactly as it
    /// sits on disk.
    ///
    /// `cache` only replaces parsing an unchanged file; enrichment and cross-file resolution still run
    /// over the whole project, so a warm analysis returns exactly what a cold one would.
    public func analyzeProject(
        at rootURL: URL,
        allowedLanguages: [CodeArtifact.SourceLanguage],
        respectingGitignore: Bool = true,
        reusing cache: AnalysisCache = .disabled,
        includingFile: (String) -> Bool = { _ in true }
    ) async throws -> CodeArtifact {
        let run = try await analysisRun(
            at: rootURL, allowedLanguages: allowedLanguages, respectingGitignore: respectingGitignore,
            reusing: cache, includingFile: includingFile)
        run.evictUnneededFragments()
        return run.artifact
    }

    func analysisRun(
        at rootURL: URL,
        allowedLanguages: [CodeArtifact.SourceLanguage],
        respectingGitignore: Bool = true,
        reusing cache: AnalysisCache,
        includingFile: (String) -> Bool = { _ in true }
    ) async throws -> AnalysisRun {
        guard FileManager.default.fileExists(atPath: rootURL.path) else {
            throw ValidationError("Source directory does not exist: \(rootURL.path)")
        }
        let fragments = cache.openProject()
        let project = try await parseProject(
            at: rootURL, allowedLanguages: allowedLanguages, respectingGitignore: respectingGitignore,
            reusing: fragments, includingFile: includingFile)
        guard let artifact = assemble(project) else {
            throw ValidationError("No source files could be parsed in \(rootURL.path).")
        }
        return AnalysisRun(
            artifact, of: project, storedIn: fragments,
            isComplete: allowedLanguages.isEmpty && respectingGitignore && !project.leftOutFiles)
    }

    private func parseProject(
        at rootURL: URL,
        allowedLanguages: [CodeArtifact.SourceLanguage],
        respectingGitignore: Bool,
        reusing fragments: ProjectFragments?,
        includingFile: (String) -> Bool
    ) async throws -> ParsedProject {
        let reads = DirectoryReadCache(listingCounter: directoryEnumerationCounter)
        let gitignore = respectingGitignore
            ? GitignoreFilter(root: rootURL, excludingDirectories: excludedDirectories, reads: reads)
            : nil
        let specs = projectDiscovery.discoverSourceSpecs(
            in: rootURL, requestedLanguages: allowedLanguages, reading: reads
        )
        try Task.checkCancellation()

        guard !specs.isEmpty else {
            throw NoSourceFilesError(directory: rootURL, requestedLanguages: allowedLanguages)
        }

        let collection = sourceCollection(at: rootURL, over: specs, gitignore: gitignore, reads: reads)
        try Task.checkCancellation()
        var project = ParsedProject(
            discoveredRoots: specs.discoveredRoots(relativeTo: rootURL), diagnostics: gitignore?.diagnostics ?? [])
        for spec in specs.mergedByLanguage {
            guard let codeParser = parser(for: spec.language) else {
                assertionFailure(
                    "No parser registered for language \(spec.language); wire it into AnalysisService.parsers."
                )
                continue
            }
            let collected = collectFiles(for: codeParser, in: spec, from: collection, includingFile: includingFile)
            project.leftOutFiles = project.leftOutFiles || collected.leftOutFiles
            let parsed = try await SourceFileBatchParser(
                codeParser: codeParser, rootURL: rootURL,
                concurrencyLimit: fileParsingConcurrencyLimit, maximumFileBytes: maximumSourceFileBytes,
                sharedParses: sharedParses, fragments: fragments
            ).parse(collected.files)
            project.parts.append(ParsedProject.Part(
                language: spec.language, files: parsed.files,
                diagnostics: spec.diagnostics + collected.diagnostics + parsed.diagnostics))
        }
        return project
    }

    /// Enriches and merges; `nil` when no part yields anything.
    func assemble(_ project: ParsedProject) -> CodeArtifact? {
        let modules = ModuleMap(roots: project.discoveredRoots.map(\.path), filePaths: [])
        let scoped = project.parts.map { part in
            part.files.map { $0.artifact.scopingTypeIDs(modules: modules) }
        }
        // Only a name one module declares non-privately in several files collides; every part is in.
        let collisions = CollidingTypeIDs(files: scoped.flatMap(\.self))
        let partArtifacts = zip(project.parts, scoped).compactMap { part, files in
            assemble(part, files: files.map(collisions.disambiguating), discoveredRoots: project.discoveredRoots)
        }
        guard let combined = CodeArtifact(merging: partArtifacts, countingInto: mergeElementCounter) else {
            return nil
        }
        // Runs on the final merged artifact; the rest of `enriched(using:)` runs
        // per-language-group before parts are merged, so it can't see cross-part call receivers.
        var result = combined.resolvingCallSiteReceivers()
        result.metadata.discoveredRoots = project.discoveredRoots
        result.metadata.parseDiagnostics.append(contentsOf: project.diagnostics)
        return result
    }

    private func sourceCollection(
        at rootURL: URL, over specs: [SourceSpec], gitignore: GitignoreFilter?, reads: DirectoryReadCache
    ) -> SourceCollection {
        SourceCollection(
            rootURL: rootURL,
            index: SourceFileIndex(
                sourceDirs: specs.flatMap(\.sourceDirs),
                extensions: Set(parsers.flatMap(\.fileExtensions).map { $0.lowercased() }),
                excludingDirectories: excludedDirectories,
                reads: reads
            ),
            gitignore: gitignore
        )
    }

    /// Enriches by each file's own `metadata.sourceLanguage`, which may differ from the part's, in first-seen order.
    private func assemble(
        _ part: ParsedProject.Part, files: [CodeArtifact], discoveredRoots: [CodeArtifact.DiscoveredRoot]
    ) -> CodeArtifact? {
        guard let fallback = parser(for: part.language)?.configuration else { return nil }
        var byLanguage: [CodeArtifact.SourceLanguage: [CodeArtifact]] = [:]
        var order: [CodeArtifact.SourceLanguage] = []
        for file in files {
            let language = file.metadata.sourceLanguage
            if byLanguage[language] == nil {
                order.append(language)
            }
            byLanguage[language, default: []].append(file)
        }
        let enriched = enrichPerLanguage(
            (byLanguage: byLanguage, order: order), nominal: part.language, fallback: fallback,
            discoveredRoots: discoveredRoots
        )
        guard !part.diagnostics.isEmpty else { return enriched }
        var result = enriched ?? CodeArtifact(metadata: CodeArtifact.Metadata(sourceLanguage: part.language))
        result.metadata.parseDiagnostics.append(contentsOf: part.diagnostics)
        return result
    }

    /// Skips every registered language's build-output/dependency directories (plus the universal VCS
    /// dir), not just `codeParser`'s own, then the spec's own excluded paths, before applying
    /// `includingFile`. A symbolic link the walk could not resolve (dangling, or outside the caller's
    /// security scope) becomes a `.skipped` diagnostic, the same promise the per-file size ceiling
    /// makes for a file that exists but is too big.
    private func collectFiles(
        for codeParser: any CodeParser,
        in spec: SourceSpec,
        from collection: SourceCollection,
        includingFile: (String) -> Bool
    ) -> (files: [URL], diagnostics: [ParseDiagnostic], leftOutFiles: Bool) {
        let rootURL = collection.rootURL
        let diagnostics = collection.index.unresolvedLinks(under: spec.sourceDirs).map { unresolved in
            ParseDiagnostic(
                location: SourceLocation(filePath: unresolved.relativePath(from: rootURL), line: 0, column: 0),
                kind: .skipped,
                message: "symbolic link could not be resolved"
            )
        }
        var leftOutFiles = false
        let files = collection.index
            .files(withExtensions: Set(codeParser.fileExtensions), under: spec.sourceDirs)
            .removingDuplicates { $0.standardizedFileURL.path }
            .filter { !spec.excludes($0) }
            .filter { url in
                let path = url.relativePath(from: rootURL)
                guard collection.gitignore?.includes(path) ?? true else { return false }
                let included = includingFile(path)
                leftOutFiles = leftOutFiles || !included
                return included
            }
        return (files, diagnostics, leftOutFiles)
    }

    /// Runs the enrichment pipeline once per detected language, each with that language's configuration
    /// (resolved from the registry; `fallback` covers a language the registry doesn't know). The part's
    /// nominal language is emitted first so the merged artifact's top-level `sourceLanguage` matches it.
    private func enrichPerLanguage(
        _ parsed: (byLanguage: [CodeArtifact.SourceLanguage: [CodeArtifact]], order: [CodeArtifact.SourceLanguage]),
        nominal: CodeArtifact.SourceLanguage,
        fallback: LanguageConfiguration,
        discoveredRoots: [CodeArtifact.DiscoveredRoot]
    ) -> CodeArtifact? {
        var order = parsed.order
        guard !order.isEmpty else { return nil }
        if let index = order.firstIndex(of: nominal), index != 0 {
            order.remove(at: index)
            order.insert(nominal, at: 0)
        }

        var enrichedGroups: [CodeArtifact] = []
        enrichedGroups.reserveCapacity(order.count)
        for language in order {
            guard let files = parsed.byLanguage[language],
                  var group = CodeArtifact(merging: files, countingInto: mergeElementCounter)
            else { continue }
            let configuration = registry.configuration(for: language) ?? fallback
            // Enrichment names each file's module as id scoping did only when it knows the roots.
            group.metadata.discoveredRoots = discoveredRoots
            // Stamp each type with its language before enrichment so provenance survives into the
            // merged artifact for later per-type classification.
            enrichedGroups.append(group.stampingSourceLanguage(language)
                .enriched(using: LanguageConfigurationResolver(single: configuration), counting: typeFlattenCounter))
        }

        guard var combined = CodeArtifact(merging: enrichedGroups, countingInto: mergeElementCounter) else {
            return nil
        }
        if combined.metadata.toolVersion == nil {
            combined.metadata.toolVersion = AcaiConstants.standard.toolVersion
        }
        return combined
    }
}

extension URL {
    /// Returns a path relative to `base`, or the last path component if unrelated.
    /// Comparison is on a path-component boundary so a sibling directory sharing a name prefix
    /// (e.g. `/a/foobar` vs. base `/a/foo`) is treated as unrelated rather than yielding a corrupted
    /// `bar/...` relative path.
    ///
    /// Both sides are symlink-resolved before comparing: the directory enumerator canonicalizes paths
    /// it walks, while `base` (as passed to `analyzeProject(at:)`) often isn't (e.g. `/var/...` on a
    /// platform where it's a symlink to `/private/var/...`). Comparing raw strings there would fail
    /// the prefix check for every file, collapsing every path to a bare filename.
    func relativePath(from base: URL) -> String {
        if let literal = path.relativeToDirectory(base.path) { return literal }
        if let resolved = resolvingSymlinksInPath().path.relativeToDirectory(base.resolvingSymlinksInPath().path) {
            return resolved
        }
        return lastPathComponent
    }
}

extension String {
    /// The receiver expressed relative to `directory`, or `nil` when it does not sit under it.
    ///
    /// The literal path is tried before the symlink-resolved one so a directory symlinked into the
    /// project keeps the path the user pointed at — `Sources/Foo.swift` rather than wherever the
    /// link happens to land — and a codebase therefore reads the same whether a directory is linked
    /// in or copied in place.
    fileprivate func relativeToDirectory(_ directory: String) -> String? {
        let base = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        if self == base { return "" }
        guard hasPrefix(base + "/") else { return nil }
        return String(dropFirst(base.count + 1))
    }
}
