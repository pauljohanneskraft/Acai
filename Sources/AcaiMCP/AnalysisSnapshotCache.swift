import Foundation
import MCP
import AcaiCore
import AcaiLibrary

/// The in-process cache behind every tool: one enriched `CodeArtifact` per project path and language
/// filter, reused across a task until the tree changes (or a tool passes `refresh`). A miss assembles the
/// analysis from the shared `FragmentStore`, parsing only files it does not hold, so a later MCP session
/// starts warm. An `actor` so concurrent tool calls serialize safely on the cache.
actor AnalysisSnapshotCache {
    private struct Key: Hashable {
        let path: String
        let languages: Set<CodeArtifact.SourceLanguage>
    }

    private struct Entry {
        let fingerprint: CodeStateFingerprint
        let artifact: CodeArtifact
    }

    private let service: AnalysisService
    private let store: FragmentStore
    private let languageResolver = SourceLanguageResolver()
    private var entries: [Key: Entry] = [:]

    /// Counts in-memory misses, so this is the observable proof a snapshot is being reused.
    private(set) var analysisCount = 0

    var snapshotCount: Int { entries.count }

    init(service: AnalysisService = .standard, store: FragmentStore = .standard) {
        self.service = service
        self.store = store
    }

    /// `path` is a source directory to analyze, or a `.json` artifact file to decode (a stored
    /// baseline, used by `acai_diff`).
    func artifact(path: String, languageNames: [String] = [], refresh: Bool = false) async throws -> CodeArtifact {
        let url = resolvedURL(for: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw MCPError.invalidParams("Path does not exist: \(path)")
        }
        let isStoredArtifact = !isDirectory.boolValue && url.pathExtension == "json"
        let languages = isStoredArtifact ? [] : languageResolver.resolve(names: languageNames)
        let key = Key(path: url.path, languages: Set(languages))
        let fingerprint = currentFingerprint(for: key)
        if !refresh, let cached = entries[key], cached.fingerprint == fingerprint {
            return cached.artifact
        }
        let artifact = isStoredArtifact
            ? try decodeArtifact(at: url)
            : try await analyze(
                url, languages: languages, reusing: AnalysisCache(store: store, for: url, reparsing: refresh))
        analysisCount += 1
        entries = entries.filter { other, entry in
            guard other.path == key.path else { return true }
            return other != key && entry.fingerprint == currentFingerprint(for: other)
        }
        entries[key] = Entry(fingerprint: fingerprint, artifact: artifact)
        return artifact
    }

    nonisolated func resolvedURL(for path: String) -> URL {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Differs by filter even for the same tree, because the filter decides which source directories are found.
    private func currentFingerprint(for key: Key) -> CodeStateFingerprint {
        service.sourceTreeFingerprint(
            of: URL(fileURLWithPath: key.path),
            allowedLanguages: key.languages.sorted { $0.rawValue < $1.rawValue })
    }

    private func analyze(
        _ url: URL, languages: [CodeArtifact.SourceLanguage], reusing cache: AnalysisCache
    ) async throws -> CodeArtifact {
        do {
            return try await service.analyzeProject(at: url, allowedLanguages: languages, reusing: cache)
        } catch let error as NoSourceFilesError {
            let hint = error.requestedLanguages.isEmpty
                ? "Point 'path' at a directory with sources in a supported language: "
                    + "\(languageResolver.names.joined(separator: ", "))."
                : "Change 'languages', or omit it to analyze every language."
            throw MCPError.invalidParams("\(error.localizedDescription) \(hint)")
        }
    }

    private func decodeArtifact(at url: URL) throws -> CodeArtifact {
        let artifact: CodeArtifact
        do {
            artifact = try JSONDecoder().decode(CodeArtifact.self, from: Data(contentsOf: url))
        } catch {
            throw MCPError.invalidParams(
                "Could not read an Açaí artifact from \(url.path): \(error.localizedDescription)")
        }
        try validateSchemaVersion(of: artifact, at: url.path)
        do {
            try AnalysisService.standard.registry.validateLanguages(of: artifact)
        } catch {
            throw MCPError.invalidParams("Could not use the artifact at \(url.path): \(error.localizedDescription)")
        }
        return artifact
    }

    /// Rejects an artifact newer than this build understands, naming both versions rather than
    /// letting the mismatch surface later as some unrelated tool failure.
    private func validateSchemaVersion(of artifact: CodeArtifact, at path: String) throws {
        guard artifact.schemaVersion <= CodeArtifact.currentSchemaVersion else {
            throw MCPError.invalidParams(
                "Açaí artifact at \(path) has schema version \(artifact.schemaVersion), but this build of Açaí "
                + "supports up to \(CodeArtifact.currentSchemaVersion). Regenerate it with a newer build."
            )
        }
    }
}
