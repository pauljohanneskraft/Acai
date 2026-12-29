import AcaiCore
import Foundation
import Testing
@testable import AcaiApp

@Suite("An edit is still there after a relaunch", .timeLimit(.minutes(1)))
@MainActor
struct ProjectEditRelaunchTests {
    @Test(arguments: [
        Edit("add a project") { $0.model.editing.addProject(title: "Added", subtitle: "") },
        Edit("add a codebase") {
            $0.model.editing.addCodebase(to: $0.projectID, name: "Added", directoryURL: $0.baseDir)
        },
        Edit("delete a codebase") { await $0.model.editing.removeCodebase($0.codebaseID) },
        Edit("drop a folder") {
            $0.model.editing.addCodebases(from: [DroppedFolder(url: $0.baseDir)], to: $0.projectID)
        },
        Edit("add a generated diagram") {
            _ = $0.model.diagrams.add(to: $0.projectID, codebaseID: $0.codebaseID, content: .packageDiagram)
        },
        Edit("duplicate a generated diagram") { _ = $0.model.diagrams.duplicate($0.generatedID) },
        Edit("make a generated diagram from a selection") {
            _ = $0.model.diagrams.createDiagramFromSelection($0.generatedID, selectedNodeIDs: ["A"])
        },
        Edit("delete a generated diagram") { $0.model.diagrams.remove($0.generatedID) },
        Edit("add a freeform diagram") { _ = $0.model.freeforms.add(to: $0.projectID, name: "Added") },
        Edit("delete a freeform diagram") { $0.model.freeforms.remove($0.freeformID) },
        Edit("duplicate a freeform diagram") { _ = $0.model.freeforms.duplicate($0.freeformID) },
        Edit("make a freeform diagram from a selection") {
            _ = $0.model.freeforms.createDiagramFromSelection($0.freeformID, selectedNodeIDs: ["A"])
        },
        Edit("save a generated diagram as freeform") {
            $0.model.saveAsFreeformDiagram(id: $0.generatedID, positions: [:], scale: 1, offset: .zero)
        }
    ])
    func survives(_ edit: Edit) async {
        let fixture = Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.baseDir) }
        let before = fixture.store.projects

        await edit.apply(fixture)

        #expect(fixture.store.projects != before)
        #expect(Set(ProjectStore(baseDir: fixture.baseDir).projects) == Set(fixture.store.projects))
    }

    struct Edit: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let apply: @MainActor @Sendable (Fixture) async -> Void

        init(_ description: String, apply: @escaping @MainActor @Sendable (Fixture) async -> Void) {
            testDescription = description
            self.apply = apply
        }
    }

    /// Two saved projects; the second holds an analysed codebase and a diagram of each kind.
    @MainActor
    struct Fixture {
        let baseDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-edit-relaunch-tests-\(UUID().uuidString)", isDirectory: true)
        let store: ProjectStore
        let model: ProjectBrowserViewModel
        let projectID: UUID
        let codebaseID = UUID()
        let generatedID: UUID
        let freeformID: UUID

        init() {
            store = ProjectStore(baseDir: baseDir)
            let generated = GeneratedDiagram(name: "G", content: .classDiagram(.init()), codebaseID: codebaseID)
            let freeform = FreeformDiagram(name: "F")
            let codebase = Codebase(
                id: codebaseID, name: "C", directoryPath: baseDir.appendingPathComponent("source").path)
            let project = Project(
                title: "Edited", subtitle: "", codebases: [codebase],
                generatedDiagramIDs: [generated.id], freeformDiagramIDs: [freeform.id])
            projectID = project.id
            generatedID = generated.id
            freeformID = freeform.id
            store.projects = [Project(title: "Other", subtitle: ""), project]
            for project in store.projects { store.saveProject(project) }
            store.saveGeneratedDiagram(generated)
            store.saveFreeformDiagram(freeform)
            store.artifacts[codebaseID] = CodeArtifact(metadata: .init(sourceLanguage: .swift, filePaths: []))
            model = ProjectBrowserViewModel(store: store)
        }
    }
}
