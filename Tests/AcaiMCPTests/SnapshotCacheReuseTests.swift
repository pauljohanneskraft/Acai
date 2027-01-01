import AcaiCore
import AcaiLibrary
import AcaiTestSupport
import Foundation
import Testing
@testable import AcaiMCP

@Suite("Snapshot Cache Reuse", .timeLimit(.minutes(1)))
struct SnapshotCacheReuseTests {

    private func withProject(_ body: (URL) async throws -> Void) async throws {
        try await MCPTestSupport.withTempDirectory { directory in
            let project = LocalSnapshotFileSystem().resolvedURL(for: directory.path)
            try write("A", in: project)
            try await body(project)
        }
    }

    private func write(_ name: String, in directory: URL) throws {
        try name.write(to: directory.appendingPathComponent("\(name).fx"), atomically: true, encoding: .utf8)
    }

    private func cache(
        analyzer: any ProjectAnalyzer = AnalysisService(parsers: [CountingFixtureParser()]),
        fileSystem: any SnapshotFileSystem = FakeSnapshotFileSystem(), capacity: Int = 8
    ) -> AnalysisSnapshotCache {
        AnalysisSnapshotCache(
            service: analyzer, store: MCPTestSupport.freshStore(), fileSystem: fileSystem, capacity: capacity)
    }

    private func waitForCallers(_ count: Int, of cache: AnalysisSnapshotCache) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while await cache.waitingCallerCount != count {
            try #require(ContinuousClock.now < deadline, "never had \(count) waiting callers")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - Shared runs

    @Test func concurrentCallsShareOneAnalysis() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            async let first = cache.artifact(path: project.path)
            async let second = cache.artifact(path: project.path)
            try await waitForCallers(2, of: cache)
            #expect(await cache.analysisCount == 1)
            await analyzer.gate.open()
            #expect(try await first == second)
            #expect(await cache.snapshotCount == 1)
        }
    }

    @Test func aCallAfterAnEditDoesNotJoinTheRunFromBeforeIt() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            async let before = cache.artifact(path: project.path)
            try await waitForCallers(1, of: cache)
            try write("B", in: project)
            async let after = cache.artifact(path: project.path)
            try await waitForCallers(2, of: cache)
            #expect(await cache.analysisCount == 2)
            await analyzer.gate.open()
            _ = try await (before, after)
        }
    }

    @Test func aRefreshDoesNotJoinAnOrdinaryRun() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            async let ordinary = cache.artifact(path: project.path)
            async let refreshed = cache.artifact(path: project.path, refresh: true)
            try await waitForCallers(2, of: cache)
            #expect(await cache.analysisCount == 2)
            await analyzer.gate.open()
            _ = try await (ordinary, refreshed)
        }
    }

    @Test func aCancelledCallLeavesTheAnalysisToTheOthers() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            let cancelled = Task { try await cache.artifact(path: project.path) }
            let other = Task { try await cache.artifact(path: project.path) }
            try await waitForCallers(2, of: cache)
            cancelled.cancel()
            try await waitForCallers(1, of: cache)
            await analyzer.gate.open()
            #expect(try await other.value.types.count == 1)
            #expect(await cache.analysisCount == 1)
        }
    }

    @Test func cancellingTheOnlyCallStopsTheAnalysis() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            let only = Task { try await cache.artifact(path: project.path) }
            try await waitForCallers(1, of: cache)
            only.cancel()
            try await waitForCallers(0, of: cache)
            await analyzer.gate.open()
            await #expect(throws: CancellationError.self) { try await only.value }
            #expect(await cache.snapshotCount == 0)
        }
    }

    @Test func aCallAfterACancelledOneStartsItsOwnRun() async throws {
        try await withProject { project in
            let analyzer = HeldAnalyzer()
            let cache = cache(analyzer: analyzer)
            let cancelled = Task { try await cache.artifact(path: project.path) }
            try await waitForCallers(1, of: cache)
            cancelled.cancel()
            try await waitForCallers(0, of: cache)
            let next = Task { try await cache.artifact(path: project.path) }
            try await waitForCallers(1, of: cache)
            await analyzer.gate.open()
            #expect(try await next.value.types.count == 1)
            #expect(await cache.analysisCount == 2)
        }
    }

    @Test func aFailedAnalysisIsNotRepeatedToTheNextCall() async throws {
        try await withProject { project in
            let cache = cache()
            let baseline = project.appendingPathComponent("baseline.json")
            try Data("{".utf8).write(to: baseline)
            await #expect(throws: (any Error).self) { try await cache.artifact(path: baseline.path) }
            #expect(await cache.waitingCallerCount == 0)

            let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
            try JSONEncoder().encode(artifact).write(to: baseline)
            #expect(try await cache.artifact(path: baseline.path) == artifact)
        }
    }

    // MARK: - Watched trees

    @Test func aCallOnAWatchedUnchangedTreeReadsNothing() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer, fileSystem: fileSystem)
            let first = try await cache.artifact(path: project.path)
            let reads = fileSystem.readCount.value
            #expect(try await cache.artifact(path: project.path) == first)
            #expect(fileSystem.readCount.value == reads)
            #expect(analyzer.treeReadCount.value == 1)
            #expect(await cache.analysisCount == 1)
        }
    }

    @Test func aWatchedTreeReachedByAnotherSpellingIsNotWalkedAgain() async throws {
        try await withProject { project in
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer)
            _ = try await cache.artifact(path: project.path)
            _ = try await cache.artifact(path: project.path + "/.")
            #expect(analyzer.treeReadCount.value == 1)
        }
    }

    @Test func aWatchedTreeAnswersEachFilterWithItsOwnAnalysis() async throws {
        try await withProject { project in
            try "B".write(to: project.appendingPathComponent("B.swift"), atomically: true, encoding: .utf8)
            let swift = CodeArtifact.SourceLanguage(rawValue: "swift")
            let cache = cache(analyzer: AnalysisService(
                parsers: [CountingFixtureParser(), CountingFixtureParser(swift, fileExtension: "swift")]))
            #expect(try await cache.artifact(path: project.path).types.count == 2)
            let filtered = try await cache.artifact(path: project.path, languageNames: ["swift"])
            #expect(filtered.types.count == 1)
            #expect(await cache.analysisCount == 2)
        }
    }

    @Test func aStoredArtifactIsReadOnEveryCallInsteadOfWatched() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer, fileSystem: fileSystem)
            let baseline = project.appendingPathComponent("baseline.json")
            let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
            try JSONEncoder().encode(artifact).write(to: baseline)
            for _ in 0..<2 { #expect(try await cache.artifact(path: baseline.path) == artifact) }
            #expect(fileSystem.watches.value.isEmpty)
            #expect(analyzer.treeReadCount.value == 2)
        }
    }

    @Test(arguments: ["", "/."])
    func aRefreshOfAWatchedUnchangedTreeAnalyzesAgain(suffix: String) async throws {
        try await withProject { project in
            let cache = cache()
            _ = try await cache.artifact(path: project.path)
            _ = try await cache.artifact(path: project.path + suffix, refresh: true)
            #expect(await cache.analysisCount == 2)
        }
    }

    @Test func aChangeInAWatchedTreeIsAnalyzed() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let cache = cache(fileSystem: fileSystem)
            _ = try await cache.artifact(path: project.path)
            try write("B", in: project)
            fileSystem.watches.value.last?.changed.value = true
            #expect(try await cache.artifact(path: project.path).types.count == 2)
        }
    }

    @Test func aCallAsksTheWatchOfAChangedTreeOnce() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let cache = cache(fileSystem: fileSystem)
            _ = try await cache.artifact(path: project.path)
            let watch = try #require(fileSystem.watches.value.last)
            watch.changed.value = true
            _ = try await cache.artifact(path: project.path)
            #expect(watch.checkCount.value == 1)
        }
    }

    @Test func anEditWhileTheTreeIsReadIsNoticed() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer, fileSystem: fileSystem)
            analyzer.editAfterTreeRead.value = {
                fileSystem.watches.value.forEach { $0.changed.value = true }
            }
            _ = try await cache.artifact(path: project.path)
            _ = try await cache.artifact(path: project.path)
            #expect(analyzer.treeReadCount.value == 2)
        }
    }

    /// A build writes into directories no analysis reads.
    @Test func anEventWithoutASourceChangeIsReadOnceAndKeepsTheAnalysis() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem()
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer, fileSystem: fileSystem)
            _ = try await cache.artifact(path: project.path)
            fileSystem.watches.value.last?.changed.value = true
            for _ in 0..<3 { _ = try await cache.artifact(path: project.path) }
            #expect(await cache.analysisCount == 1)
            #expect(analyzer.treeReadCount.value == 2)
        }
    }

    @Test func aTreeThatCannotBeWatchedIsReadOnEveryCall() async throws {
        try await withProject { project in
            let fileSystem = FakeSnapshotFileSystem(canWatch: false)
            let analyzer = TreeReadCountingAnalyzer()
            let cache = cache(analyzer: analyzer, fileSystem: fileSystem)
            _ = try await cache.artifact(path: project.path)
            try write("B", in: project)
            #expect(try await cache.artifact(path: project.path).types.count == 2)
            #expect(analyzer.treeReadCount.value == 2)
        }
    }

    /// The watch reports only the project's directory, so an edit behind the link causes no event.
    @Test(arguments: ["Linked", "Linked.fx"])
    func aTreeWithALinkOutOfItIsReadOnEveryCall(link: String) async throws {
        try await withProject { root in
            let project = root.appendingPathComponent("project", isDirectory: true)
            let shared = root.appendingPathComponent("shared", isDirectory: true)
            for directory in [project, shared] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try write("A", in: project)
            try write("B", in: shared)
            let target = link.hasSuffix(".fx") ? shared.appendingPathComponent("B.fx") : shared
            try FileManager.default.createSymbolicLink(
                at: project.appendingPathComponent(link), withDestinationURL: target)
            let cache = cache()
            _ = try await cache.artifact(path: project.path)
            try "edited".write(to: shared.appendingPathComponent("B.fx"), atomically: true, encoding: .utf8)
            _ = try await cache.artifact(path: project.path)
            #expect(await cache.analysisCount == 2)
        }
    }

    // MARK: - Capacity

    @Test func onlyTheMostRecentlyUsedSnapshotsAreKept() async throws {
        try await withProject { root in
            let projects = try ["one", "two", "three"].map { name in
                let project = root.appendingPathComponent(name, isDirectory: true)
                try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
                try write("A", in: project)
                return project.path
            }
            let cache = cache(capacity: 2)
            for index in [0, 1, 0, 2] {
                _ = try await cache.artifact(path: projects[index])
                #expect(await cache.snapshotCount <= 2)
            }
            #expect(await cache.analysisCount == 3)
            _ = try await cache.artifact(path: projects[0])
            #expect(await cache.analysisCount == 3, "the project used last but one is kept")
            _ = try await cache.artifact(path: projects[1])
            #expect(await cache.analysisCount == 4, "the project unused for longest was dropped")
        }
    }

    @Test func eightSnapshotsAreKeptByDefault() async throws {
        try await withProject { root in
            let cache = AnalysisSnapshotCache(
                service: AnalysisService(parsers: [CountingFixtureParser()]), store: MCPTestSupport.freshStore())
            for index in 0..<10 {
                let project = root.appendingPathComponent("\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
                try write("A", in: project)
                _ = try await cache.artifact(path: project.path)
            }
            #expect(await cache.snapshotCount == 8)
        }
    }

    // MARK: - File events

    #if os(macOS)
    @Test func fileEventsReportAnEditAndNothingElse() async throws {
        try await withProject { project in
            for round in 0..<20 {
                var watch = try #require(FileEventTreeWatch(directory: project, timeout: 20))
                // Events of earlier edits can still arrive after a watch starts.
                while watch.hasChanged {
                    watch = try #require(FileEventTreeWatch(directory: project, timeout: 20))
                }
                #expect(!watch.hasChanged)
                try write("Edit\(round)", in: project)
                #expect(watch.hasChanged)
            }
        }
    }
    #endif
}
