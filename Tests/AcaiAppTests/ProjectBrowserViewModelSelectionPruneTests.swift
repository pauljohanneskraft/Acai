import Foundation
import Testing
import AcaiCore
@testable import AcaiApp

/// Every window's view model follows the one shared store, so a burst of store changes must cost one
/// animated selection prune, not one per change.
@Suite("ProjectBrowserViewModel selection prune", .timeLimit(.minutes(1)))
@MainActor
struct ProjectBrowserViewModelSelectionPruneTests {
    private func makeModel() -> ProjectBrowserViewModel {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-prune-tests-\(UUID().uuidString)", isDirectory: true)
        let store = ProjectStore(
            baseDir: tempDir, analysisStore: AnalysisStore(directory: tempDir.appendingPathComponent("analysis-store")))
        return ProjectBrowserViewModel(store: store)
    }

    @Test("Ten store changes in one main-actor turn run one prune")
    func aBurstOfStoreChangesPrunesOnce() async {
        let model = makeModel()

        for _ in 0..<10 { model.store.objectWillChange.send() }
        await model.pendingSelectionPrune?.value

        #expect(model.selectionPruneRuns == 1)
    }

    @Test("A change arriving after the previous prune ran schedules another")
    func aLaterStoreChangePrunesAgain() async {
        let model = makeModel()

        model.store.objectWillChange.send()
        await model.pendingSelectionPrune?.value
        model.store.objectWillChange.send()
        await model.pendingSelectionPrune?.value

        #expect(model.selectionPruneRuns == 2)
    }
}
