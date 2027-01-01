import CoreGraphics
import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiApp

private struct CountingFreeformWriter: StoreWriting {
    struct Write {
        let diagram: FreeformDiagram
        let wasOnMainThread: Bool
    }

    let writes = Locked<[Write]>([])
    let interceptor = Locked<(@Sendable (() throws -> Void) throws -> Void)?>(nil)
    private let writeStarted: AsyncStream<Void>
    private let startWrite: AsyncStream<Void>.Continuation

    init() {
        (writeStarted, startWrite) = AsyncStream.makeStream()
    }

    func write(_ value: some Encodable, to url: URL) throws {
        guard let diagram = value as? FreeformDiagram else { return try DiskStoreWriter().write(value, to: url) }
        let write = Write(diagram: diagram, wasOnMainThread: Thread.isMainThread)
        writes.withValue { $0.append(write) }
        startWrite.yield()
        let writeToDisk = { try DiskStoreWriter().write(diagram, to: url) }
        guard let interceptor = interceptor.value else { return try writeToDisk() }
        try interceptor(writeToDisk)
    }

    func write(
        _ artifact: CodeArtifact, sourcePath: String, fingerprint: CodeStateFingerprint, in store: AnalysisStore
    ) throws {
        try DiskStoreWriter().write(artifact, sourcePath: sourcePath, fingerprint: fingerprint, in: store)
    }

    func waitForWrites(_ count: Int) async {
        if writes.value.count >= count { return }
        for await _ in writeStarted where writes.value.count >= count { break }
    }
}

@Suite("How freeform edits reach the disk", .timeLimit(.minutes(2)))
@MainActor
struct FreeformDiagramSaveTests {
    /// Long enough that only a write that skips the debounce happens during a test.
    private static let never = Duration.seconds(600)

    @Test func aBurstOfFieldEditsIsOneWriteOffTheMainActor() async throws {
        let fixture = try Fixture(saveDebounce: .milliseconds(50))
        defer { fixture.cleanUp() }

        for count in 1...20 { fixture.canvas.members.updateNodeName("A", name: "Name \(count)") }
        #expect(fixture.writes.isEmpty)
        await fixture.store.freeformDiagramWriter.flush()

        #expect(fixture.writes.count == 1)
        #expect(fixture.writes.filter(\.wasOnMainThread).isEmpty)
        #expect(try fixture.storedDiagram().nodes.map(\.name) == ["Name 20", "B"])
    }

    @Test func typingIsNotWrittenBeforeItPauses() async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }

        for name in ["R", "Re"] {
            fixture.canvas.members.updateNodeName("A", name: name)
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(fixture.writes.isEmpty)
    }

    @Test(arguments: [
        Edit("add a node") { $0.canvas.addNode(kind: .actor, name: "C", at: .zero) },
        Edit("delete a node") { $0.canvas.removeNode("A") },
        Edit("add an edge") { $0.canvas.addEdge(from: "A", to: "B", kind: .association) },
        Edit("save a checkpoint") { $0.canvas.saveCheckpoint(named: "Draft") },
        Edit("rename the diagram") { $0.model.freeforms.rename($0.diagramID, name: "Renamed") }
    ])
    func aStructuralEditIsWrittenAtOnceOffTheMainActor(_ edit: Edit) async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }

        edit.apply(fixture)
        await fixture.writer.waitForWrites(1)

        #expect(fixture.writes.map(\.diagram) == [fixture.store.freeformDiagrams[fixture.diagramID]])
        #expect(fixture.writes.filter(\.wasOnMainThread).isEmpty)
    }

    @Test func undoAndRedoAreWrittenAtOnceOffTheMainActor() async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }
        fixture.canvas.members.updateNodeName("A", name: "Renamed")

        fixture.canvas.undo()
        await fixture.writer.waitForWrites(1)
        fixture.canvas.redo()
        await fixture.writer.waitForWrites(2)

        #expect(fixture.writes.map(\.diagram.nodes[0].name) == ["A", "Renamed"])
        #expect(fixture.writes.filter(\.wasOnMainThread).isEmpty)
    }

    @Test func typingDoesNotDelayAStructuralEdit() async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }

        fixture.canvas.removeNode("B")
        fixture.canvas.members.updateNodeName("A", name: "Renamed")

        await fixture.writer.waitForWrites(1)
        #expect(fixture.writes.map { $0.diagram.nodes.map(\.name) } == [["Renamed"]])
    }

    @Test func typingAfterAFailedStructuralEditWaitsForItsPauseAgain() async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }
        fixture.writer.interceptor.value = { _ in throw CocoaError(.fileWriteOutOfSpace) }
        fixture.canvas.removeNode("B")
        await fixture.writer.waitForWrites(1)
        try #require(fixture.writes.count == 1)
        await fixture.store.freeformDiagramWriter.flush()
        #expect(fixture.store.lastError != nil)

        fixture.canvas.members.updateNodeName("A", name: "Renamed")
        try await Task.sleep(for: .milliseconds(200))

        #expect(fixture.writes.count == 1)
    }

    @Test func aWaitingEditIsSavedWhenTheAppStops() throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }
        fixture.canvas.members.updateNodeName("A", name: "Renamed")

        fixture.store.saveWaitingDiagrams()

        #expect(try fixture.storedDiagram().nodes.map(\.name) == ["Renamed", "B"])
    }

    @Test func aDeletedDiagramIsNotWrittenBack() throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }
        fixture.canvas.members.updateNodeName("A", name: "Renamed")

        fixture.model.freeforms.remove(fixture.diagramID)
        fixture.store.saveWaitingDiagrams()

        #expect(fixture.writes.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    /// Once the deletion starts, the write gives it half a second to finish first.
    @Test func aWriteUnderWayDoesNotBringADeletedDiagramBack() async throws {
        let fixture = try Fixture(saveDebounce: Self.never)
        defer { fixture.cleanUp() }
        let deletionStarted = DispatchSemaphore(value: 0)
        let deleted = DispatchSemaphore(value: 0)
        let (writeLanded, landWrite) = AsyncStream.makeStream(of: Void.self)
        fixture.writer.interceptor.value = { writeToDisk in
            _ = deletionStarted.wait(timeout: .now() + 5)
            _ = deleted.wait(timeout: .now() + 0.5)
            try writeToDisk()
            landWrite.yield()
        }
        fixture.canvas.removeNode("B")
        await fixture.writer.waitForWrites(1)

        deletionStarted.signal()
        fixture.model.freeforms.remove(fixture.diagramID)
        deleted.signal()

        for await _ in writeLanded { break }
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    struct Edit: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let apply: @MainActor @Sendable (Fixture) -> Void

        init(_ description: String, apply: @escaping @MainActor @Sendable (Fixture) -> Void) {
            testDescription = description
            self.apply = apply
        }
    }

    /// An open freeform diagram with the nodes `A` and `B`, already on disk.
    @MainActor
    struct Fixture {
        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-freeform-save-tests-\(UUID().uuidString)", isDirectory: true)
        fileprivate let writer = CountingFreeformWriter()
        let store: ProjectStore
        let model: ProjectBrowserViewModel
        let canvas = FreeformDiagramViewModel()
        let diagramID: UUID

        init(saveDebounce: Duration) throws {
            store = ProjectStore(baseDir: baseDir, writer: writer, saveDebounce: saveDebounce)
            model = ProjectBrowserViewModel(store: store)
            let project = Project(title: "Demo", subtitle: "")
            store.projects = [project]
            diagramID = try #require(model.freeforms.add(to: project.id, name: "Sketch"))
            var diagram = try #require(store.freeformDiagrams[diagramID])
            diagram.nodes = ["A", "B"].map {
                FreeformDiagram.Node(
                    id: $0, name: $0, content: .type(.init(typeKind: .class)), positionX: 0, positionY: 0)
            }
            store.saveFreeformDiagram(diagram)
            canvas.configure(diagramID: diagramID, browserModel: model)
            writer.writes.value = []
        }

        fileprivate var writes: [CountingFreeformWriter.Write] { writer.writes.value }

        var fileURL: URL { store.freeformDiagramURL(diagramID) }

        func storedDiagram() throws -> FreeformDiagram {
            try JSONDecoder().decode(FreeformDiagram.self, from: Data(contentsOf: fileURL))
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: baseDir)
        }
    }
}
