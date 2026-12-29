import Foundation

/// One source tree's parsed files in a ``FragmentStore``.
public struct AnalysisCache: Sendable {

    /// Reuses and persists nothing — for a tree no later analysis revisits.
    public static let disabled = AnalysisCache(optionalStore: nil, sourcePath: "", reparsing: false)

    private let store: FragmentStore?
    private let sourcePath: String
    private let reparsing: Bool

    /// `reparsing` stores the result as usual but reads nothing stored before.
    public init(store: FragmentStore = .standard, for directory: URL, reparsing: Bool = false) {
        self.init(
            optionalStore: store,
            sourcePath: directory.standardizedFileURL.resolvingSymlinksInPath().path,
            reparsing: reparsing)
    }

    /// Keeps the parsed files beside `analysisStore`.
    public init(store analysisStore: AnalysisStore, for directory: URL) {
        self.init(store: FragmentStore(beside: analysisStore), for: directory)
    }

    private init(optionalStore: FragmentStore?, sourcePath: String, reparsing: Bool) {
        self.store = optionalStore
        self.sourcePath = sourcePath
        self.reparsing = reparsing
    }

    /// `nil` when disabled, so an uncached analysis fingerprints no files.
    func openProject() -> ProjectFragments? {
        guard let store else { return nil }
        return ProjectFragments(
            store: store,
            index: store.projectIndex(forSourceAt: sourcePath) ?? ProjectIndex(sourcePath: sourcePath),
            reparsing: reparsing)
    }
}

/// One source tree's stored fragments as an analysis found them.
struct ProjectFragments: Sendable {
    let store: FragmentStore
    let index: ProjectIndex
    let reparsing: Bool

    /// Found without reading the file; `nil` when it changed or was never parsed.
    func unchangedFile(
        at relativePath: String, language: CodeArtifact.SourceLanguage, fingerprint: SourceFileFingerprint
    ) async -> ParsedFile? {
        guard !reparsing, let file = index.files[language.rawValue]?[relativePath], file.matches(fingerprint)
        else { return nil }
        return await storedFile(file.fragment, at: relativePath, fingerprint: fingerprint)
    }

    func storedFile(
        _ digest: ContentDigest, at relativePath: String, fingerprint: SourceFileFingerprint
    ) async -> ParsedFile? {
        guard !reparsing, store.holdsFragment(digest),
              let artifact = await LargeStackRunner.standard.run({ store.fragment(digest) })
        else { return nil }
        return ParsedFile(artifact: artifact, record: ParsedFile.StoredRecord(
            path: relativePath, file: ProjectIndex.File(fingerprint, fragment: digest)))
    }

    func store(
        _ artifact: CodeArtifact, as digest: ContentDigest, at relativePath: String, fingerprint: SourceFileFingerprint
    ) async -> ParsedFile {
        if !reparsing || !store.holdsFragment(digest) {
            await LargeStackRunner.standard.run { store.write(artifact, as: digest) }
        }
        return ParsedFile(artifact: artifact, record: ParsedFile.StoredRecord(
            path: relativePath, file: ProjectIndex.File(fingerprint, fragment: digest)))
    }

    /// Writes the index only when the source tree changed, and reports whether it did. Best effort: a failed
    /// write only costs the next analysis a parse.
    func save(_ files: [String: [String: ProjectIndex.File]], completeAnalysis: StoredAnalysis?) -> Bool {
        var updated = index
        if let completeAnalysis {
            updated.files = files
            updated.completeAnalysis = completeAnalysis
        } else {
            updated.merge(files)
        }
        guard updated != index else {
            store.markUsed(sourcePath: index.sourcePath)
            return false
        }
        try? store.write(updated)
        return true
    }
}
