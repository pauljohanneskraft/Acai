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
    private let languageResolver = SourceLanguageResolver()
    private var snapshots: LeastRecentlyUsed<Key, Snapshot>
    private var runs: [Request: Run] = [:]

    /// Counts in-memory misses, so this is the observable proof a snapshot is being reused.
    private(set) var analysisCount = 0

    var snapshotCount: Int { snapshots.count }

    var waitingCallerCount: Int { runs.values.reduce(0) { $0 + $1.callerCount } }

    init(
        service: any ProjectAnalyzer = AnalysisService.standard, store: FragmentStore = .standard, capacity: Int = 8
    ) {
        self.service = service
        self.store = store
        self.snapshots = LeastRecentlyUsed(capacity: capacity)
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
        if !refresh, let cached = snapshots.value(for: key), cached.fingerprint == fingerprint {
            return cached.artifact
        }

        let request = Request(key: key, fingerprint: fingerprint, reparsing: refresh)
        let task = runs[request]?.task ?? start(request) {
            isStoredArtifact
                ? try self.decodeArtifact(at: url)
                : try await self.analyze(
                    url, languages: languages,
                    reusing: AnalysisCache(store: self.store, for: url, reparsing: refresh))
        }
        let result = await waitForResult(of: task, for: request)
        finish(task, for: request, with: result)
        return try result.get()
    }

    nonisolated func resolvedURL(for path: String) -> URL {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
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
        _ task: Task<CodeArtifact, any Error>, for request: Request, with result: Result<CodeArtifact, any Error>
    ) {
        guard runs[request]?.task == task else { return }
        runs[request] = nil
        guard case .success(let artifact) = result else { return }
        snapshots.removeAll { key, snapshot in
            key.path == request.key.path && key != request.key
                && snapshot.fingerprint != currentFingerprint(for: key)
        }
        snapshots.insert(Snapshot(fingerprint: request.fingerprint, artifact: artifact), for: request.key)
    }

    /// Differs by filter even for the same tree, because the filter decides which source directories are found.
    private func currentFingerprint(for key: Key) -> CodeStateFingerprint {
        service.sourceTreeFingerprint(
            of: URL(fileURLWithPath: key.path),
            allowedLanguages: key.languages.sorted { $0.rawValue < $1.rawValue })
    }

    nonisolated private func analyze(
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

    nonisolated private func decodeArtifact(at url: URL) throws -> CodeArtifact {
        let artifact: CodeArtifact
        do {
            let data = try Data(contentsOf: url)
            if let header = try? JSONDecoder().decode(SchemaHeader.self, from: data) {
                try validateSchemaVersion(header.schemaVersion, at: url.path)
            }
            artifact = try JSONDecoder().decode(CodeArtifact.self, from: data)
        } catch let error as MCPError {
            throw error
        } catch {
            throw MCPError.invalidParams(
                "Could not read an Açaí artifact from \(url.path): \(error.localizedDescription)")
        }
        do {
            try AnalysisService.standard.registry.validateLanguages(of: artifact)
        } catch {
            throw MCPError.invalidParams("Could not use the artifact at \(url.path): \(error.localizedDescription)")
        }
        return artifact
    }

    private struct SchemaHeader: Decodable {
        let schemaVersion: Int
    }

    /// Names both versions, which a failure to decode another version's shape would not.
    nonisolated private func validateSchemaVersion(_ schemaVersion: Int, at path: String) throws {
        guard schemaVersion == CodeArtifact.currentSchemaVersion else {
            throw MCPError.invalidParams(
                "Açaí artifact at \(path) has schema version \(schemaVersion), but this build of Açaí "
                + "reads \(CodeArtifact.currentSchemaVersion). Regenerate it with this build."
            )
        }
    }
}
