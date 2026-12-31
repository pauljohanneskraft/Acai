import Foundation
import MCP
import AcaiCore
import AcaiLibrary

/// The in-process cache behind every tool: one enriched `CodeArtifact` per project path and language
/// filter, reused across a task until the tree changes (or a tool passes `refresh`). A miss assembles the
/// analysis from the shared `FragmentStore`, parsing only files it does not hold, so a later MCP session
/// starts warm. Concurrent calls that need the same analysis share one run.
actor AnalysisSnapshotCache {
    private struct Key: Hashable {
        let path: String
        let languages: Set<CodeArtifact.SourceLanguage>
    }

    private struct Snapshot {
        let fingerprint: CodeStateFingerprint
        let artifact: CodeArtifact
        let watch: (any TreeWatch)?
    }

    private struct Request: Hashable {
        let key: Key
        let fingerprint: CodeStateFingerprint
        let reparsing: Bool
    }

    private struct Run {
        let task: Task<CodeArtifact, any Error>
        var callerCount = 0
    }

    private let service: any ProjectAnalyzer
    private let store: FragmentStore
    private let fileSystem: any SnapshotFileSystem
    private let languageResolver = SourceLanguageResolver()
    private var snapshots: LeastRecentlyUsed<Key, Snapshot>
    private var runs: [Request: Run] = [:]

    /// Counts in-memory misses, so this is the observable proof a snapshot is being reused.
    private(set) var analysisCount = 0

    var snapshotCount: Int { snapshots.count }

    var waitingCallerCount: Int { runs.values.reduce(0) { $0 + $1.callerCount } }

    init(
        service: any ProjectAnalyzer = AnalysisService.standard, store: FragmentStore = .standard,
        fileSystem: any SnapshotFileSystem = LocalSnapshotFileSystem(), capacity: Int = 8
    ) {
        self.service = service
        self.store = store
        self.fileSystem = fileSystem
        self.snapshots = LeastRecentlyUsed(capacity: capacity)
    }

    /// `path` is a source directory to analyze, or a `.json` artifact file to decode (a stored
    /// baseline, used by `acai_diff`).
    func artifact(path: String, languageNames: [String] = [], refresh: Bool = false) async throws -> CodeArtifact {
        let requestedLanguages = languageResolver.resolve(names: languageNames)
        let unresolvedKey = Key(path: path, languages: Set(requestedLanguages))
        if !refresh, let artifact = unchangedArtifact(for: unresolvedKey) { return artifact }

        let url = fileSystem.resolvedURL(for: path)
        guard let isDirectory = fileSystem.isDirectory(at: url) else {
            throw MCPError.invalidParams("Path does not exist: \(path)")
        }
        let isStoredArtifact = !isDirectory && url.pathExtension == "json"
        let languages = isStoredArtifact ? [] : requestedLanguages
        let key = Key(path: url.path, languages: Set(languages))
        if !refresh, key != unresolvedKey, let artifact = unchangedArtifact(for: key) { return artifact }

        // Watching starts before the tree is read, so a change in between isn't missed.
        let watch = isDirectory ? fileSystem.watchTree(at: url) : nil
        let fingerprint = fileSystem.fingerprint(of: url)
        if !refresh, let cached = snapshots.value(for: key), cached.fingerprint == fingerprint {
            snapshots.insert(
                Snapshot(fingerprint: fingerprint, artifact: cached.artifact, watch: watch), for: key)
            return cached.artifact
        }

        let request = Request(key: key, fingerprint: fingerprint, reparsing: refresh)
        let task = runs[request]?.task ?? start(request) {
            isStoredArtifact
                ? try self.decodeArtifact(at: url)
                : try await self.service.analyzeProject(
                    at: url, allowedLanguages: languages,
                    reusing: AnalysisCache(store: self.store, for: url, reparsing: refresh))
        }
        let result = await waitForResult(of: task, for: request)
        finish(task, for: request, with: result, watch: watch)
        return try result.get()
    }

    nonisolated func resolvedURL(for path: String) -> URL {
        fileSystem.resolvedURL(for: path)
    }

    /// Answers without reading the disk; `nil` when only reading it can tell.
    private func unchangedArtifact(for key: Key) -> CodeArtifact? {
        guard let snapshot = snapshots.value(for: key), let watch = snapshot.watch, !watch.hasChanged
        else { return nil }
        return snapshot.artifact
    }

    private func start(
        _ request: Request, analysis: @escaping @Sendable () async throws -> CodeArtifact
    ) -> Task<CodeArtifact, any Error> {
        analysisCount += 1
        let task = Task(operation: analysis)
        runs[request] = Run(task: task)
        return task
    }

    /// Cancels the run once every caller waiting for it was cancelled.
    private func waitForResult(
        of task: Task<CodeArtifact, any Error>, for request: Request
    ) async -> Result<CodeArtifact, any Error> {
        runs[request]?.callerCount += 1
        return await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            Task { await self.leave(task, for: request) }
        }
    }

    private func leave(_ task: Task<CodeArtifact, any Error>, for request: Request) {
        guard runs[request]?.task == task else { return }
        runs[request]?.callerCount -= 1
        if runs[request]?.callerCount == 0 {
            runs[request] = nil
            task.cancel()
        }
    }

    /// Only the first of a run's callers to resume stores its snapshot.
    private func finish(
        _ task: Task<CodeArtifact, any Error>, for request: Request,
        with result: Result<CodeArtifact, any Error>, watch: (any TreeWatch)?
    ) {
        guard runs[request]?.task == task else { return }
        runs[request] = nil
        guard case .success(let artifact) = result else { return }
        let fingerprint = request.fingerprint
        snapshots.removeAll { $0.path == request.key.path && $1.fingerprint != fingerprint }
        snapshots.insert(Snapshot(fingerprint: fingerprint, artifact: artifact, watch: watch), for: request.key)
    }

    nonisolated private func decodeArtifact(at url: URL) throws -> CodeArtifact {
        let artifact: CodeArtifact
        do {
            artifact = try JSONDecoder().decode(CodeArtifact.self, from: Data(contentsOf: url))
        } catch {
            throw MCPError.invalidParams(
                "Could not read an Açaí artifact from \(url.path): \(error.localizedDescription)")
        }
        try validateSchemaVersion(of: artifact, at: url.path)
        return artifact
    }

    /// Rejects an artifact newer than this build understands, naming both versions rather than
    /// letting the mismatch surface later as some unrelated tool failure.
    nonisolated private func validateSchemaVersion(of artifact: CodeArtifact, at path: String) throws {
        guard artifact.schemaVersion <= CodeArtifact.currentSchemaVersion else {
            throw MCPError.invalidParams(
                "Açaí artifact at \(path) has schema version \(artifact.schemaVersion), but this build of Açaí "
                + "supports up to \(CodeArtifact.currentSchemaVersion). Regenerate it with a newer build."
            )
        }
    }
}
