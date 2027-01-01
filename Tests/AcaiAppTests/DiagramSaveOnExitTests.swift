import CoreGraphics
import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiApp

private struct InterceptedDiagramWriter: StoreWriting {
    typealias Write = @Sendable () throws -> Void

    let interceptor = Locked<(@Sendable (GeneratedDiagram, Write) throws -> Void)?>(nil)

    func write(_ value: some Encodable, to url: URL) throws {
        guard let diagram = value as? GeneratedDiagram, let interceptor = interceptor.value else {
            return try DiskStoreWriter().write(value, to: url)
        }
        try interceptor(diagram) { try DiskStoreWriter().write(diagram, to: url) }
    }

    func write(
        _ artifact: CodeArtifact, sourcePath: String, fingerprint: CodeStateFingerprint, in store: AnalysisStore
    ) throws {
        try DiskStoreWriter().write(artifact, sourcePath: sourcePath, fingerprint: fingerprint, in: store)
    }
}

private struct DiskFull: Error {}

@Suite("Diagram saves when the app is suspended or quits", .timeLimit(.minutes(2)))
@MainActor
struct DiagramSaveOnExitTests {
    private let writer = InterceptedDiagramWriter()
    private let assertion = BackgroundAssertionSpy()

    private func makeModel(debounce: Duration = .seconds(10)) -> (ProjectBrowserViewModel, projectID: UUID) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-exit-tests-\(UUID().uuidString)", isDirectory: true)
        let store = ProjectStore(
            baseDir: tempDir, writer: writer, saveDebounce: debounce, backgroundTask: assertion
        )
        let project = Project(
            id: UUID(), title: "P", subtitle: "",
            codebases: [Codebase(id: UUID(), name: "C", directoryPath: tempDir.path)]
        )
        store.projects = [project]
        return (ProjectBrowserViewModel(store: store), project.id)
    }

    private func addDiagram(to model: ProjectBrowserViewModel, _ projectID: UUID) throws -> UUID {
        let codebaseID = try #require(model.store.projects.first?.codebases.first?.id)
        return try #require(model.diagrams.add(to: projectID, codebaseID: codebaseID, content: .packageDiagram))
    }

    private func recenter(_ model: ProjectBrowserViewModel, _ diagramID: UUID, offsetX: CGFloat) {
        model.diagrams.updatePositions(
            diagramID: diagramID, positions: [:], scale: 1, offset: CGPoint(x: offsetX, y: 0), debounced: true)
    }

    private func storedOffset(_ model: ProjectBrowserViewModel, _ diagramID: UUID) throws -> Double {
        let data = try Data(contentsOf: model.store.generatedDiagramURL(diagramID))
        return try JSONDecoder().decode(GeneratedDiagram.self, from: data).canvasOffsetX
    }

    @Test func everyWaitingDiagramIsOnDiskWhenTheCallReturns() throws {
        let (model, projectID) = makeModel()
        let first = try addDiagram(to: model, projectID)
        let second = try addDiagram(to: model, projectID)
        recenter(model, first, offsetX: 5)
        recenter(model, first, offsetX: 11)
        recenter(model, second, offsetX: 22)

        model.store.saveWaitingDiagrams()

        #expect(try storedOffset(model, first) == 11)
        #expect(try storedOffset(model, second) == 22)
    }

    @Test func aSavedDiagramIsNotWrittenAgain() throws {
        let (model, projectID) = makeModel()
        let diagramID = try addDiagram(to: model, projectID)
        let writes = Locked(0)
        writer.interceptor.value = { _, write in
            writes.withValue { $0 += 1 }
            try write()
        }
        recenter(model, diagramID, offsetX: 11)

        model.store.saveWaitingDiagrams()
        model.store.saveWaitingDiagrams()

        #expect(writes.value == 1)
    }

    @Test func aFinishedTrailingWriteIsNotRepeated() async throws {
        let (model, projectID) = makeModel(debounce: .zero)
        let diagramID = try addDiagram(to: model, projectID)
        let writes = Locked(0)
        writer.interceptor.value = { _, write in
            writes.withValue { $0 += 1 }
            try write()
        }
        recenter(model, diagramID, offsetX: 11)
        await model.store.generatedDiagramWriter.flush()

        model.store.saveWaitingDiagrams()

        #expect(writes.value == 1)
    }

    @Test func aDeletedDiagramIsNotWrittenBack() throws {
        let (model, projectID) = makeModel()
        let diagramID = try addDiagram(to: model, projectID)
        recenter(model, diagramID, offsetX: 11)
        model.diagrams.remove(diagramID)

        model.store.saveWaitingDiagrams()

        #expect(!FileManager.default.fileExists(atPath: model.store.generatedDiagramURL(diagramID).path))
    }

    @Test func aFailedSaveKeepsThePreviousFileAndIsTriedAgain() throws {
        let (model, projectID) = makeModel()
        let diagramID = try addDiagram(to: model, projectID)
        recenter(model, diagramID, offsetX: 11)
        model.store.saveWaitingDiagrams()
        writer.interceptor.value = { _, _ in throw DiskFull() }
        recenter(model, diagramID, offsetX: 22)

        model.store.saveWaitingDiagrams()

        #expect(try storedOffset(model, diagramID) == 11)
        #expect(model.store.lastError != nil)

        writer.interceptor.value = nil
        model.store.saveWaitingDiagrams()

        #expect(try storedOffset(model, diagramID) == 22)
    }

    @Test func aTrailingWriteThatFailedIsTriedAgain() async throws {
        let (model, projectID) = makeModel(debounce: .zero)
        let diagramID = try addDiagram(to: model, projectID)
        writer.interceptor.value = { _, _ in throw DiskFull() }
        recenter(model, diagramID, offsetX: 11)
        await model.store.generatedDiagramWriter.flush()
        #expect(model.store.lastError != nil)
        writer.interceptor.value = nil

        model.store.saveWaitingDiagrams()

        #expect(try storedOffset(model, diagramID) == 11)
    }

    /// Once the newer save starts, the older write gives it half a second to land first.
    @Test func aTrailingWriteUnderWayDoesNotLandOnTopOfTheNewerState() async throws {
        let (model, projectID) = makeModel(debounce: .zero)
        let diagramID = try addDiagram(to: model, projectID)
        let (olderStarted, startOlder) = AsyncStream.makeStream(of: Void.self)
        let (olderLanded, landOlder) = AsyncStream.makeStream(of: Void.self)
        let newerStarted = DispatchSemaphore(value: 0)
        let newerLanded = DispatchSemaphore(value: 0)
        writer.interceptor.value = { diagram, write in
            guard diagram.canvasOffsetX == 11 else {
                try write()
                newerLanded.signal()
                return
            }
            startOlder.yield()
            newerStarted.wait()
            _ = newerLanded.wait(timeout: .now() + 0.5)
            try write()
            landOlder.yield()
        }
        recenter(model, diagramID, offsetX: 11)
        for await _ in olderStarted { break }
        recenter(model, diagramID, offsetX: 22)

        newerStarted.signal()
        model.store.saveWaitingDiagrams()

        for await _ in olderLanded { break }
        #expect(try storedOffset(model, diagramID) == 22)
    }

    /// Once the deletion starts, the write gives it half a second to finish first.
    @Test func aTrailingWriteUnderWayDoesNotBringADeletedDiagramBack() async throws {
        let (model, projectID) = makeModel(debounce: .zero)
        let diagramID = try addDiagram(to: model, projectID)
        let (writeStarted, startWrite) = AsyncStream.makeStream(of: Void.self)
        let (writeLanded, landWrite) = AsyncStream.makeStream(of: Void.self)
        let deletionStarted = DispatchSemaphore(value: 0)
        let deleted = DispatchSemaphore(value: 0)
        writer.interceptor.value = { _, write in
            startWrite.yield()
            deletionStarted.wait()
            _ = deleted.wait(timeout: .now() + 0.5)
            try write()
            landWrite.yield()
        }
        recenter(model, diagramID, offsetX: 11)
        for await _ in writeStarted { break }

        deletionStarted.signal()
        model.diagrams.remove(diagramID)
        deleted.signal()

        for await _ in writeLanded { break }
        #expect(!FileManager.default.fileExists(atPath: model.store.generatedDiagramURL(diagramID).path))
    }

    @Test func aFailedTrailingWriteOfADeletedDiagramIsNotReported() async throws {
        let (model, projectID) = makeModel(debounce: .zero)
        let deletedID = try addDiagram(to: model, projectID)
        let keptID = try addDiagram(to: model, projectID)
        let (writeStarted, startWrite) = AsyncStream.makeStream(of: Void.self)
        let deletionStarted = DispatchSemaphore(value: 0)
        writer.interceptor.value = { diagram, write in
            guard diagram.id == deletedID else { return try write() }
            startWrite.yield()
            deletionStarted.wait()
            throw DiskFull()
        }
        recenter(model, deletedID, offsetX: 11)
        for await _ in writeStarted { break }

        deletionStarted.signal()
        model.diagrams.remove(deletedID)
        // Reaches the main actor after the failure does.
        recenter(model, keptID, offsetX: 22)
        await model.store.generatedDiagramWriter.flush()

        #expect(try storedOffset(model, keptID) == 22)
        #expect(model.store.lastError == nil)
    }

    @Test func anEditMadeDuringATrailingWriteIsStillSaved() async throws {
        let (model, projectID) = makeModel(debounce: .milliseconds(200))
        let diagramID = try addDiagram(to: model, projectID)
        let (olderStarted, startOlder) = AsyncStream.makeStream(of: Void.self)
        let newerScheduled = DispatchSemaphore(value: 0)
        writer.interceptor.value = { diagram, write in
            if diagram.canvasOffsetX == 11 {
                startOlder.yield()
                newerScheduled.wait()
            }
            try write()
        }
        recenter(model, diagramID, offsetX: 11)
        for await _ in olderStarted { break }

        recenter(model, diagramID, offsetX: 22)
        newerScheduled.signal()
        await model.store.generatedDiagramWriter.flush()

        #expect(try storedOffset(model, diagramID) == 22)
    }

    @Test func backgroundTimeIsHeldWhileWriting() throws {
        let (model, projectID) = makeModel()
        let diagramID = try addDiagram(to: model, projectID)
        let heldWhileWriting = Locked(false)
        writer.interceptor.value = { [assertion] _, write in
            heldWhileWriting.value = MainActor.assumeIsolated { assertion.isHeld }
            try write()
        }
        recenter(model, diagramID, offsetX: 11)

        model.store.saveWaitingDiagrams()

        #expect(heldWhileWriting.value)
        #expect(!assertion.isHeld)
    }
}
