import Combine
import CoreGraphics
import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiApp

@Suite("Memory pressure", .timeLimit(.minutes(1)))
@MainActor
struct MemoryPressureTests {
    private let baseDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("acai-memory-pressure-\(UUID().uuidString)", isDirectory: true)
    private let pressure = MemoryPressureSource(observesSystem: false)
    private let measured = ["A": CGSize(width: 310, height: 170), "B": CGSize(width: 290, height: 130)]

    private var artifact: CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["A.swift"]),
            types: ["A", "B"].map {
                TypeDeclaration(id: $0, name: $0, qualifiedName: $0, kind: .class, accessLevel: .public)
            })
    }

    private func makeStore() -> ProjectStore {
        ProjectStore(baseDir: baseDir, memoryPressure: pressure)
    }

    private func makeClassDiagram() -> ClassDiagramViewModel {
        let model = ClassDiagramViewModel(
            codebase: Codebase(name: "Demo", directoryPath: "/tmp/demo"), artifact: artifact)
        model.updateMeasuredSizes(measured)
        model.observe(pressure)
        return model
    }

    private func makeFreeformDiagram(in browser: ProjectBrowserViewModel) -> FreeformDiagramViewModel {
        let model = FreeformDiagramViewModel()
        model.configure(diagramID: UUID(), browserModel: browser)
        model.updateMeasuredSizes(measured)
        return model
    }

    private func publishCount<Model: ObservableObject>(of model: Model, during action: () -> Void) -> Int
    where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        var count = 0
        let subscription = model.objectWillChange.sink { count += 1 }
        action()
        subscription.cancel()
        return count
    }

    private func fillAnalyses(of browser: ProjectBrowserViewModel) async throws {
        let projectID = browser.editing.addProject(title: "Demo", subtitle: "")
        for index in 0..<2 {
            browser.editing.addCodebase(
                to: projectID, name: "C\(index)", directoryURL: baseDir.appendingPathComponent("c\(index)"))
        }
        for id in try #require(browser.store.projects.first?.codebases.map(\.id)) {
            browser.store.artifacts[id] = artifact
            await browser.ensureAnalysisLoaded(codebaseID: id)
            #expect(browser.analysis(for: id) != nil)
        }
        await browser.pendingSelectionPrune?.value
        browser.selection = nil
    }

    private func fillComparisons(of browser: ProjectBrowserViewModel) {
        for ref in ["one", "two"] {
            let snapshot = ProjectBrowserViewModel.ComparisonKey(directory: "/tmp/demo", ref: ref)
            browser.comparisonArtifacts[snapshot] = artifact
            browser.comparisonDisplayCache[snapshot] = artifact
            browser.comparisonAnalyses[snapshot] = CodebaseAnalysis(artifact: artifact, configuration: nil)
            browser.comparisonRecency.use(snapshot)
            let mergeBase = ProjectBrowserViewModel.MergeBaseKey(directory: "/tmp/demo", base: "main", head: ref)
            browser.resolvedMergeBases[mergeBase] = ref
            browser.mergeBaseRecency.use(mergeBase)
        }
    }

    @Test func aSystemSourceCanBeReleasedOffTheMainActor() async {
        let source = Locked<MemoryPressureSource?>(MemoryPressureSource())

        await Task.detached { source.value = nil }.value

        #expect(source.value == nil)
    }

    @Test func oneEventPurgesEveryViewModelExactlyOnce() {
        let store = makeStore()
        let windows = [ProjectBrowserViewModel(store: store), ProjectBrowserViewModel(store: store)]
        let classDiagram = makeClassDiagram()
        let freeform = makeFreeformDiagram(in: windows[0])
        #expect(classDiagram.nodeSizes == measured)
        #expect(freeform.measuredNodeSizes == measured)

        pressure.post()

        #expect(windows.map(\.memoryPressurePurges) == [1, 1])
        #expect(classDiagram.measurementPass == 1)
        #expect(freeform.measurementPass == 1)
        #expect(classDiagram.nodeSizes.isEmpty)
        #expect(freeform.measuredNodeSizes.isEmpty)
    }

    @Test func observingAgainOnReappearanceDoesNotPurgeTwice() {
        let browser = ProjectBrowserViewModel(store: makeStore())
        let classDiagram = makeClassDiagram()
        let freeform = makeFreeformDiagram(in: browser)
        classDiagram.observe(pressure)
        freeform.configure(diagramID: UUID(), browserModel: browser)

        pressure.post()

        #expect(classDiagram.measurementPass == 1)
        #expect(freeform.measurementPass == 1)
    }

    @Test func aPurgeOfSeveralCachesPublishesOnce() async throws {
        let store = makeStore()
        let browser = ProjectBrowserViewModel(store: store)
        try await fillAnalyses(of: browser)
        fillComparisons(of: browser)

        var storeChanges = 0
        let browserChanges = publishCount(of: browser) {
            storeChanges = publishCount(of: store) { pressure.post() }
        }

        #expect(storeChanges <= 1)
        #expect(browserChanges == 1)
        #expect(browser.derivedCaches.entryCount == 0)
        #expect(browser.comparisonDisplayCache.isEmpty)
    }

    @Test func aPurgeKeepsTheDisplayedAnalysisAndTheOnesInFlight() async throws {
        let browser = ProjectBrowserViewModel(store: makeStore())
        try await fillAnalyses(of: browser)
        let ids = try #require(browser.store.projects.first?.codebases.map(\.id))
        let inFlight = UUID()
        browser.derivedCaches.analyses[inFlight] = .computing(browser.analysisToken(for: inFlight))
        browser.selection = .codebase(ids[0])

        pressure.post()

        #expect(Set(browser.derivedCaches.analyses.keys) == [ids[0], inFlight])
        #expect(browser.analysis(for: ids[0]) != nil)
    }

    @Test func aPurgeWithNothingToDropPublishesNothing() {
        let browser = ProjectBrowserViewModel(store: makeStore())

        #expect(publishCount(of: browser) { pressure.post() } == 0)
    }

    @Test func aClassDiagramPublishesOncePerPurgeAndOncePerRemeasurement() {
        let diagram = makeClassDiagram()

        #expect(publishCount(of: diagram) { pressure.post() } == 1)
        #expect(publishCount(of: diagram) { diagram.updateMeasuredSizes(measured) } == 1)
        #expect(diagram.nodeSizes == measured)
        #expect(publishCount(of: diagram) { diagram.updateMeasuredSizes(measured) } == 0)
    }

    @Test func aFreeformDiagramPublishesOncePerPurgeAndOncePerRemeasurement() {
        let browser = ProjectBrowserViewModel(store: makeStore())
        let diagram = makeFreeformDiagram(in: browser)

        #expect(publishCount(of: diagram) { pressure.post() } == 1)
        #expect(publishCount(of: diagram) { diagram.updateMeasuredSizes(measured) } == 1)
        #expect(diagram.measuredNodeSizes == measured)
        #expect(publishCount(of: diagram) { diagram.updateMeasuredSizes(measured) } == 0)
    }

    @Test func aFreeformDiagramsFirstMeasurementPublishesNothing() {
        let diagram = FreeformDiagramViewModel()

        #expect(publishCount(of: diagram) { diagram.updateMeasuredSizes(measured) } == 0)
        #expect(diagram.measuredNodeSizes == measured)
    }

    @Test func aFreeformNodeThatGrowsReplacesItsMeasuredSize() {
        let diagram = makeFreeformDiagram(in: ProjectBrowserViewModel(store: makeStore()))
        let taller = CGSize(width: 310, height: 240)

        diagram.updateMeasuredSizes(["A": taller])

        #expect(diagram.measuredNodeSizes == ["A": taller, "B": measured["B"]])
    }

    @Test func remeasuringAfterAPurgeKeepsDraggedNodesInPlace() {
        let classDiagram = makeClassDiagram()
        classDiagram.updateDynamicTypeSize(.xxxLarge)
        let dragged = CGPoint(x: 1_234, y: 987)
        classDiagram.moveNode("A", to: dragged)

        pressure.post()
        classDiagram.updateMeasuredSizes(measured)

        #expect(classDiagram.nodePosition("A") == dragged)
    }

    @Test func aPurgeBeforeTheMeasuredLayoutPublishesOnceAndKeepsDraggedNodesInPlace() {
        let classDiagram = makeClassDiagram()
        classDiagram.updateComparison(artifact: artifact, comparison: artifact)
        let dragged = CGPoint(x: 1_234, y: 987)
        classDiagram.moveNode("A", to: dragged)
        #expect(!classDiagram.hasPerformedMeasuredLayout)

        #expect(publishCount(of: classDiagram) { pressure.post() } == 1)
        classDiagram.updateMeasuredSizes(measured)

        #expect(classDiagram.nodePosition("A") == dragged)
    }

    @Test func aPurgeDoesNotCountADiagramOfResizedNodesAsMeasured() {
        let classDiagram = ClassDiagramViewModel(
            codebase: Codebase(name: "Demo", directoryPath: "/tmp/demo"), artifact: artifact)
        for id in measured.keys { classDiagram.resizeNode(id, width: 300, height: 150) }
        classDiagram.observe(pressure)

        pressure.post()

        #expect(!classDiagram.hasPerformedMeasuredLayout)
    }

    enum LayoutChange: CaseIterable {
        case textSize, comparison, grouping
    }

    @Test(arguments: LayoutChange.allCases)
    func aChangeAfterAPurgeLaysOutAgain(change: LayoutChange) {
        let classDiagram = makeClassDiagram()

        pressure.post()
        switch change {
        case .textSize:
            classDiagram.updateDynamicTypeSize(.xxxLarge)
        case .comparison:
            classDiagram.updateComparison(artifact: artifact, comparison: artifact)
        case .grouping:
            var configuration = classDiagram.configuration
            configuration.grouping = .none
            classDiagram.applyConfiguration(configuration, artifact: artifact)
        }
        let outdated = CGPoint(x: 1_234, y: 987)
        classDiagram.moveNode("A", to: outdated)
        classDiagram.updateMeasuredSizes(measured)

        #expect(classDiagram.nodePosition("A") != outdated)
    }

    @Test func aNewPassReportsUnchangedSizesAgain() {
        var reported = NodeSizePreferenceKey.defaultValue
        for (id, size) in measured {
            NodeSizePreferenceKey.reduce(value: &reported) { .init(pass: 1, sizes: [id: size]) }
        }

        #expect(reported.sizes == measured)
        #expect(reported != .init(pass: 0, sizes: measured))
    }
}
