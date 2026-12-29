import AcaiCore
import AcaiTestSupport
import Combine
import Foundation
import Testing
@testable import AcaiApp

private enum StoreWrite: Equatable {
    case project(UUID)
    case generatedDiagram(UUID)
    case freeformDiagram(UUID)
    case artifact
}

private struct RecordingStoreWriter: StoreWriting {
    let writes = Locked<[StoreWrite]>([])
    let isDiskFull = Locked(false)

    func write(_ value: some Encodable, to url: URL) throws {
        if isDiskFull.value { throw CocoaError(.fileWriteOutOfSpace) }
        if let project = value as? Project {
            writes.withValue { $0.append(.project(project.id)) }
        } else if let diagram = value as? GeneratedDiagram {
            writes.withValue { $0.append(.generatedDiagram(diagram.id)) }
        } else if let diagram = value as? FreeformDiagram {
            writes.withValue { $0.append(.freeformDiagram(diagram.id)) }
        }
        try DiskStoreWriter().write(value, to: url)
    }

    func write(
        _ artifact: CodeArtifact, sourcePath: String, fingerprint: CodeStateFingerprint, in store: AnalysisStore
    ) throws {
        writes.withValue { $0.append(.artifact) }
        try DiskStoreWriter().write(artifact, sourcePath: sourcePath, fingerprint: fingerprint, in: store)
    }
}

@Suite("What an edit writes to disk", .timeLimit(.minutes(1)))
@MainActor
struct ProjectStoreSavingTests {
    @Test func settingATitleWritesThatProjectOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        #expect(fixture.writer.writes.value.isEmpty)
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.title == "Renamed")
    }

    @Test func aBurstOfKeystrokesWritesItsLastStateOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        for title in ["R", "Re", "Ren"] { fixture.model.editing.setTitle(title, projectID: fixture.projectID) }
        fixture.model.editing.setSubtitle("About", projectID: fixture.projectID)
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.title == "Ren")
        #expect(fixture.reloadedProject?.subtitle == "About")
    }

    @Test func anEditAfterAFinishedSaveIsSavedToo() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        for title in ["First", "Second"] {
            fixture.model.editing.setTitle(title, projectID: fixture.projectID)
            await fixture.store.projectSaveDebounce.flush()
            #expect(fixture.reloadedProject?.title == title)
        }
        #expect(fixture.writer.writes.value.count == 2)
    }

    @Test func anEditIsNotWrittenBeforeItsDelayIsOver() async throws {
        let fixture = try Fixture(saveDebounce: .seconds(600))
        defer { fixture.cleanUp() }

        for text in ["R", "Re"] {
            fixture.model.editing.setTitle(text, projectID: fixture.projectID)
            try await Task.sleep(for: .milliseconds(50))
            fixture.model.editing.setSubtitle(text, projectID: fixture.projectID)
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(fixture.writer.writes.value.isEmpty)
    }

    @Test func typingACodebaseNameWritesItsProjectOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let secondID = try #require(fixture.model.editing.addCodebase(
            to: fixture.projectID, name: "Second", directoryURL: fixture.baseDir))
        fixture.writer.writes.value = []

        for name in ["A", "Ap", "App"] { fixture.model.editing.updateCodebase(id: secondID, name: name) }
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.codebases.map(\.name) == ["C", "App"])
    }

    @Test func settingTheSameTitleWritesNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        fixture.model.editing.setTitle("Demo", projectID: fixture.projectID)
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value.isEmpty)
    }

    @Test func aTitleEditLeavesTheStoredAnalysisUntouched() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        #expect(await fixture.model.editing.reindex(codebaseID: fixture.codebaseID) == .completed)
        let stored = fixture.storedAnalysis(at: fixture.sourceDir)
        try "class Added {}\n".write(
            to: fixture.sourceDir.appendingPathComponent("Added.swift"), atomically: true, encoding: .utf8)

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        await fixture.store.projectSaveDebounce.flush()

        guard case .entry = stored else {
            Issue.record("expected the reindex to store an analysis")
            return
        }
        #expect(fixture.storedAnalysis(at: fixture.sourceDir) == stored)
    }

    @Test func anotherSaveOfTheProjectReplacesTheWaitingOne() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        fixture.model.editing.setGuidedRoute(.dismissed, codebaseID: fixture.codebaseID)
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.title == "Renamed")
    }

    @Test func aWaitingEditIsSavedWithoutItsTimerWhenTheAppStops() throws {
        let fixture = try Fixture(saveDebounce: .seconds(600))
        defer { fixture.cleanUp() }

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        fixture.store.saveUnsavedProjects()
        fixture.store.saveUnsavedProjects()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.title == "Renamed")
    }

    @Test func anEditThatCouldNotBeWrittenIsSavedWhenTheAppStops() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var announcements = 0
        let subscription = fixture.store.debouncedEditSaves.sink { announcements += 1 }
        defer { subscription.cancel() }

        fixture.writer.isDiskFull.value = true
        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        await fixture.store.projectSaveDebounce.flush()
        #expect(fixture.store.lastError != nil)
        #expect(announcements == 0)

        fixture.writer.isDiskFull.value = false
        fixture.store.saveUnsavedProjects()
        #expect(fixture.reloadedProject?.title == "Renamed")
        #expect(announcements == 1)
    }

    @Test(arguments: [false, true])
    func editsToTwoProjectsAreBothSaved(whenTheAppStops: Bool) async throws {
        let fixture = try Fixture(saveDebounce: whenTheAppStops ? .seconds(600) : .milliseconds(50))
        defer { fixture.cleanUp() }
        let projectIDs = [fixture.projectID, fixture.otherProjectID]

        for id in projectIDs { fixture.model.editing.setTitle("Renamed", projectID: id) }
        if whenTheAppStops {
            fixture.store.saveUnsavedProjects()
        } else {
            await fixture.store.projectSaveDebounce.flush()
        }

        let writes = fixture.writer.writes.value
        #expect(writes.count == 2)
        #expect(projectIDs.allSatisfy { writes.contains(.project($0)) })
    }

    @Test func onlyTheSaveOfADebouncedEditIsAnnounced() throws {
        let fixture = try Fixture(saveDebounce: .seconds(600))
        defer { fixture.cleanUp() }
        var announcements = 0
        let subscription = fixture.store.debouncedEditSaves.sink { announcements += 1 }
        defer { subscription.cancel() }

        fixture.store.saveProject(id: fixture.projectID)
        #expect(announcements == 0)

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        fixture.store.saveProject(id: fixture.projectID)
        fixture.store.saveProject(id: fixture.projectID)
        #expect(announcements == 1)
    }

    @Test func aWaitingEditIsSavedAfterItsWindowClosed() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        var window: ProjectBrowserViewModel? = ProjectBrowserViewModel(store: fixture.store)

        window?.editing.setTitle("Renamed", projectID: fixture.projectID)
        window = nil
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
    }

    @Test func aDeletedProjectIsNeitherEditedNorWrittenBack() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        fixture.model.editing.setTitle("Renamed", projectID: fixture.projectID)
        fixture.model.editing.removeProject(fixture.projectID)
        fixture.model.editing.setTitle("Too late", projectID: fixture.projectID)
        await fixture.store.projectSaveDebounce.flush()

        #expect(fixture.writer.writes.value.isEmpty)
        #expect(fixture.reloadedProject == nil)
        #expect(fixture.store.projects.map(\.title) == ["Other"])
    }

    @Test func addingAndDeletingADiagramWritesOnlyItAndItsProject() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        let diagramID = try #require(fixture.model.freeforms.add(to: fixture.projectID, name: "New"))
        #expect(fixture.writer.writes.value == [.freeformDiagram(diagramID), .project(fixture.projectID)])

        fixture.writer.writes.value = []
        fixture.model.freeforms.remove(diagramID)
        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
    }

    @Test func aDeletedCodebaseIsGoneAfterARelaunch() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        await fixture.model.editing.removeCodebase(fixture.codebaseID)

        #expect(fixture.writer.writes.value == [.project(fixture.projectID)])
        #expect(fixture.reloadedProject?.codebases.isEmpty == true)
    }

    @Test func deletingACodebaseKeepsTheAnalysisAnotherOneOfTheSameFolderReads() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let siblingID = try #require(fixture.model.editing.addCodebase(
            to: fixture.otherProjectID, name: "Same folder", directoryURL: fixture.sourceDir))
        fixture.model.editing.addCodebase(
            to: fixture.otherProjectID, name: "Another folder", directoryURL: fixture.baseDir)
        await fixture.model.editing.reindex(codebaseID: fixture.codebaseID)
        let stored = fixture.storedAnalysis(at: fixture.sourceDir)

        await fixture.model.editing.removeCodebase(fixture.codebaseID)
        #expect(stored != .absent)
        #expect(fixture.storedAnalysis(at: fixture.sourceDir) == stored)

        await fixture.model.editing.removeCodebase(siblingID)
        #expect(fixture.storedAnalysis(at: fixture.sourceDir) == .absent)
    }

    @Test func reindexingAMovedFolderStoresItsAnalysisWhereTheFolderIsNow() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let bookmark = try SecurityScopedBookmark(resolving: fixture.sourceDir)
        fixture.model.editing.mutateCodebase(fixture.codebaseID) { $0.securityScopedBookmark = bookmark }
        let moved = fixture.baseDir.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.moveItem(at: fixture.sourceDir, to: moved)

        #expect(await fixture.model.editing.reindex(codebaseID: fixture.codebaseID) == .completed)

        #expect(fixture.storedAnalysis(at: moved) != .absent)
    }

    /// Two projects; the first holds an analysed codebase and a diagram of each kind.
    @MainActor
    private struct Fixture {
        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-store-saving-tests-\(UUID().uuidString)", isDirectory: true)
        let writer = RecordingStoreWriter()
        let store: ProjectStore
        let model: ProjectBrowserViewModel
        let sourceDir: URL
        let codebaseID = UUID()
        let projectID: UUID
        let otherProjectID: UUID

        init(saveDebounce: Duration = .milliseconds(50)) throws {
            sourceDir = baseDir.appendingPathComponent("source", isDirectory: true)
            try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
            try "class Widget {}\n".write(
                to: sourceDir.appendingPathComponent("Widget.swift"), atomically: true, encoding: .utf8)
            store = ProjectStore(baseDir: baseDir, writer: writer, saveDebounce: saveDebounce)
            var project = Project(
                title: "Demo", subtitle: "",
                codebases: [Codebase(id: codebaseID, name: "C", directoryPath: sourceDir.path)])
            let other = Project(title: "Other", subtitle: "")
            let generated = GeneratedDiagram(name: "G", content: .packageDiagram, codebaseID: codebaseID)
            let freeform = FreeformDiagram(name: "F")
            project.generatedDiagramIDs = [generated.id]
            project.freeformDiagramIDs = [freeform.id]
            projectID = project.id
            otherProjectID = other.id
            store.projects = [project, other]
            for saved in [project, other] { store.saveProject(saved) }
            store.saveGeneratedDiagram(generated)
            store.saveFreeformDiagram(freeform)
            store.artifacts[codebaseID] = CodeArtifact(
                metadata: .init(sourceLanguage: .swift, filePaths: ["Widget.swift"]))
            model = ProjectBrowserViewModel(store: store)
            writer.writes.value = []
        }

        var reloadedProject: Project? {
            ProjectStore(baseDir: baseDir).projects.first { $0.id == projectID }
        }

        func storedAnalysis(at directory: URL) -> AnalysisStore.Lookup {
            store.analysisStore.lookup(
                forResolvedPath: directory.standardizedFileURL.resolvingSymlinksInPath().path)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: baseDir)
        }
    }
}
