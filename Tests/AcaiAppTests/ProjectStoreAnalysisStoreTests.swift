import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiApp

@Suite("Where a ProjectStore keeps its analyses (issue #488)", .timeLimit(.minutes(1)))
@MainActor
struct ProjectStoreAnalysisStoreTests {
    /// `AnalysisStore.standard` is named below, so the process is redirected first: the assertions
    /// are about the shared default store, and nothing reaches the developer's own `~/.acai` even
    /// if one of them is wrong.
    private let home = TemporaryAcaiHome.current
    private let baseDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("acai-project-store-analysis-\(UUID().uuidString)", isDirectory: true)

    @Test("An explicit base directory keeps its analyses under itself")
    func explicitBaseDirDerivesItsAnalysisStore() {
        defer { try? FileManager.default.removeItem(at: baseDir) }
        let store = ProjectStore(baseDir: baseDir)

        #expect(store.analysisStore.directory.path
            == baseDir.appendingPathComponent("analysis", isDirectory: true).path)
        #expect(store.analysisStore.directory.path != AnalysisStore.standard.directory.path)
    }

    @Test("An injected analysis store still wins over the base directory")
    func injectedAnalysisStoreIsKept() {
        defer { try? FileManager.default.removeItem(at: baseDir) }
        let injected = baseDir.appendingPathComponent("elsewhere", isDirectory: true)
        let store = ProjectStore(baseDir: baseDir, analysisStore: AnalysisStore(directory: injected))

        #expect(store.analysisStore.directory.path == injected.path)
    }

    @Test("Indexing through an explicit base directory writes nothing outside it")
    func indexingWritesOnlyUnderTheBaseDir() async throws {
        defer { try? FileManager.default.removeItem(at: baseDir) }
        let sourceDir = baseDir.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try "class Indexed {}\n".write(
            to: sourceDir.appendingPathComponent("Indexed.swift"), atomically: true, encoding: .utf8)

        let before = entryNames(in: AnalysisStore.standard.directory)
        let codebaseID = UUID()
        let store = ProjectStore(baseDir: baseDir.appendingPathComponent("store", isDirectory: true))
        store.projects = [
            Project(
                title: "P", subtitle: "",
                codebases: [Codebase(id: codebaseID, name: "C", directoryPath: sourceDir.path)])
        ]
        let model = ProjectBrowserViewModel(store: store)
        await model.editing.reindex(codebaseID: codebaseID)

        #expect(!entryNames(in: store.analysisStore.directory).isEmpty)
        #expect(entryNames(in: AnalysisStore.standard.directory) == before)
    }

    private func entryNames(in directory: URL) -> Set<String> {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return Set(contents.map(\.lastPathComponent))
    }
}
