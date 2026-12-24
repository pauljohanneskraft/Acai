import Combine
import CoreGraphics
import Testing
import AcaiCore
import AcaiDiagram
import AcaiQuality
import AcaiRender
@testable import AcaiApp

@Suite("Diagram Layout Caching")
@MainActor
struct DiagramLayoutCachingTests {

    private let emptyArtifact = CodeArtifact(metadata: .init(sourceLanguage: .swift), types: [])

    private func readEveryFrame<Model: LayoutBackedCanvas>(of model: Model) {
        model.selectNodes(in: CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000))
        _ = FitToView(nodeIDs: model.allNodeIDs, rect: { model.nodeRect($0) }).transform
        renderEveryNode(of: model)
    }

    private func renderEveryNode<Model: LayoutBackedCanvas>(of model: Model) {
        for id in model.allNodeIDs {
            _ = model.nodeFrame(id)
        }
    }

    private func publishCount<Model: LayoutBackedCanvas>(of model: Model, during action: () -> Void) -> Int
    where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        var count = 0
        let subscription = model.objectWillChange.sink { count += 1 }
        action()
        subscription.cancel()
        return count
    }

    private func expectReadsCostOneLayout<Model: LayoutBackedCanvas, Layout>(
        _ model: Model, _ store: DiagramLayoutStore<Layout>, sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        #expect(model.allNodeIDs.count >= 2, sourceLocation: sourceLocation)
        readEveryFrame(of: model)
        #expect(store.buildCount == 1, sourceLocation: sourceLocation)

        model.moveNode(try #require(model.allNodeIDs.first), to: CGPoint(x: 40, y: 50))
        readEveryFrame(of: model)
        #expect(store.buildCount == 1, sourceLocation: sourceLocation)
        #expect(store.repositionCount == 1, sourceLocation: sourceLocation)
    }

    private func expectDragRepositionsOncePerTick<Model: LayoutBackedCanvas, Layout>(
        _ model: Model, _ store: DiagramLayoutStore<Layout>, sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        model.selectAll()
        let starts = model.selectedNodePositions
        let ticks = 5
        for tick in 1...ticks {
            let publishes = publishCount(of: model) {
                model.moveSelection(from: starts, by: CGSize(width: tick * 10, height: tick * 5))
            }
            #expect(publishes == 1, sourceLocation: sourceLocation)
            renderEveryNode(of: model)
        }
        #expect(model.positionOverrides.count == model.allNodeIDs.count, sourceLocation: sourceLocation)
        #expect(store.buildCount == 1, sourceLocation: sourceLocation)
        #expect(store.repositionCount == ticks, sourceLocation: sourceLocation)
    }

    private func expectAutoPanTickRepositionsOnce<Model: LayoutBackedCanvas, Layout>(
        _ model: Model, _ store: DiagramLayoutStore<Layout>, sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) where Model.ObjectWillChangePublisher == ObservableObjectPublisher {
        renderEveryNode(of: model)
        model.selectAll()
        let publishes = publishCount(of: model) {
            model.moveSelection(from: model.selectedNodePositions, by: CGSize(width: 4, height: 4))
        }
        #expect(publishes == 1, sourceLocation: sourceLocation)
        renderEveryNode(of: model)
        #expect(model.positionOverrides.count == model.allNodeIDs.count, sourceLocation: sourceLocation)
        #expect(store.buildCount == 1, sourceLocation: sourceLocation)
        #expect(store.repositionCount == 1, sourceLocation: sourceLocation)
    }

    private func expectSourceChangeRebuilds<Model: LayoutBackedCanvas, Layout>(
        _ model: Model, _ store: DiagramLayoutStore<Layout>, changingSource: () -> Void,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) {
        renderEveryNode(of: model)
        #expect(!model.allNodeIDs.isEmpty, sourceLocation: sourceLocation)
        changingSource()
        #expect(model.allNodeIDs.isEmpty, sourceLocation: sourceLocation)
        #expect(store.buildCount == 2, sourceLocation: sourceLocation)
    }

    // MARK: - Call graph

    private func callGraphArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["A.swift"]),
            types: [
                TypeDeclaration(
                    id: "A", name: "A", qualifiedName: "A", kind: .class,
                    accessLevel: .public,
                    members: [
                        Member(name: "run", kind: .method, accessLevel: .internal, callSites: [
                            CallSite(receiver: .type("B"), methodName: "work")
                        ])
                    ],
                    location: SourceLocation(filePath: "Core/A.swift", line: 1, column: 1)
                ),
                TypeDeclaration(
                    id: "B", name: "B", qualifiedName: "B", kind: .class,
                    accessLevel: .public,
                    members: [Member(name: "work", kind: .method, accessLevel: .internal)],
                    location: SourceLocation(filePath: "Core/B.swift", line: 1, column: 1)
                )
            ]
        )
    }

    private func callGraphModel() -> (CallGraphViewModel, DiagramLayoutStore<CallGraphLayoutModel>) {
        let store = DiagramLayoutStore<CallGraphLayoutModel>()
        return (CallGraphViewModel(artifact: callGraphArtifact(), scope: .wholeCodebase, layoutStore: store), store)
    }

    @Test func callGraphMarqueeFitAndEveryFrameCostOneLayout() throws {
        let (model, store) = callGraphModel()
        try expectReadsCostOneLayout(model, store)
    }

    @Test func callGraphDragTicksRepositionWithoutRelayout() {
        let (model, store) = callGraphModel()
        expectDragRepositionsOncePerTick(model, store)
    }

    @Test func callGraphAutoPanTickRepositionsOnce() {
        let (model, store) = callGraphModel()
        expectAutoPanTickRepositionsOnce(model, store)
    }

    @Test func callGraphSourceChangeRebuildsLayout() {
        let (model, store) = callGraphModel()
        expectSourceChangeRebuilds(model, store) { model.updateComparison(artifact: emptyArtifact, comparison: nil) }
    }

    // MARK: - Package diagram

    private func packageArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [
                TypeDeclaration(
                    id: "A", name: "A", qualifiedName: "A", kind: .class,
                    accessLevel: .public,
                    location: .init(filePath: "Sources/ModuleA/A.swift", line: 1, column: 1)
                ),
                TypeDeclaration(
                    id: "B", name: "B", qualifiedName: "B", kind: .protocol,
                    accessLevel: .public,
                    location: .init(filePath: "Sources/ModuleB/B.swift", line: 1, column: 1)
                )
            ],
            relationships: [Relationship(kind: .conformance, source: "A", target: "B")]
        )
    }

    private func packageModel() -> (PackageDiagramViewModel, DiagramLayoutStore<PackageLayoutModel>) {
        let store = DiagramLayoutStore<PackageLayoutModel>()
        return (PackageDiagramViewModel(artifact: packageArtifact(), layoutStore: store), store)
    }

    @Test func packageMarqueeFitAndEveryFrameCostOneLayout() throws {
        let (model, store) = packageModel()
        try expectReadsCostOneLayout(model, store)
    }

    @Test func packageDragTicksRepositionWithoutRelayout() {
        let (model, store) = packageModel()
        expectDragRepositionsOncePerTick(model, store)
    }

    @Test func packageAutoPanTickRepositionsOnce() {
        let (model, store) = packageModel()
        expectAutoPanTickRepositionsOnce(model, store)
    }

    @Test func packageSourceChangeRebuildsLayout() {
        let (model, store) = packageModel()
        expectSourceChangeRebuilds(model, store) { model.updateComparison(artifact: emptyArtifact, comparison: nil) }
    }

    // MARK: - State diagram

    private func stateArtifact() -> CodeArtifact {
        let stateProperty = Member(
            name: "state", kind: .property,
            accessLevel: .internal,
            type: TypeReference(name: "State"),
            initialValue: .init(kind: .enumCase, text: "idle")
        )
        let load = Member(
            name: "load", kind: .method,
            accessLevel: .internal,
            assignments: [
                .init(targetName: "state", op: .assign, value: .init(kind: .enumCase, text: "loading")),
                .init(targetName: "state", op: .assign, value: .init(kind: .enumCase, text: "loaded"))
            ]
        )
        return CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [TypeDeclaration(
                id: "Loader", name: "Loader", qualifiedName: "Loader", kind: .class,
                accessLevel: .public,
                members: [stateProperty, load]
            )]
        )
    }

    private func stateModel() -> (StateDiagramViewModel, DiagramLayoutStore<StateLayoutModel>) {
        let store = DiagramLayoutStore<StateLayoutModel>()
        return (StateDiagramViewModel(
            artifact: stateArtifact(),
            configuration: StateDiagramConfiguration(typeName: "Loader", variableName: "state"),
            layoutStore: store
        ), store)
    }

    @Test func stateMarqueeFitAndEveryFrameCostOneLayout() throws {
        let (model, store) = stateModel()
        try expectReadsCostOneLayout(model, store)
    }

    @Test func stateDragTicksRepositionWithoutRelayout() {
        let (model, store) = stateModel()
        expectDragRepositionsOncePerTick(model, store)
    }

    @Test func stateAutoPanTickRepositionsOnce() {
        let (model, store) = stateModel()
        expectAutoPanTickRepositionsOnce(model, store)
    }

    @Test func stateSourceChangeRebuildsLayout() {
        let (model, store) = stateModel()
        expectSourceChangeRebuilds(model, store) { model.updateComparison(artifact: emptyArtifact, comparison: nil) }
    }

    // MARK: - Sequence diagram

    private func sequenceArtifact() -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Service.swift"]),
            types: [
                TypeDeclaration(
                    id: "Service", name: "Service", qualifiedName: "Service", kind: .class,
                    accessLevel: .public,
                    members: [
                        Member(name: "run", kind: .method, accessLevel: .internal, callSites: [
                            CallSite(receiver: .type("Repository"), methodName: "save")
                        ])
                    ]
                ),
                TypeDeclaration(
                    id: "Repository", name: "Repository", qualifiedName: "Repository", kind: .class,
                    accessLevel: .public,
                    members: [Member(name: "save", kind: .method, accessLevel: .internal)]
                )
            ]
        )
    }

    private func sequenceModel() -> (SequenceDiagramViewModel, DiagramLayoutStore<SequenceLayoutModel>) {
        let store = DiagramLayoutStore<SequenceLayoutModel>()
        return (SequenceDiagramViewModel(
            artifact: sequenceArtifact(),
            configuration: SequenceDiagramConfiguration(entryTypeName: "Service", entryMethodName: "run"),
            layoutStore: store
        ), store)
    }

    @Test func sequenceMarqueeFitAndEveryFrameCostOneLayout() throws {
        let (model, store) = sequenceModel()
        try expectReadsCostOneLayout(model, store)
    }

    @Test func sequenceDragTicksRepositionWithoutRelayout() {
        let (model, store) = sequenceModel()
        expectDragRepositionsOncePerTick(model, store)
    }

    @Test func sequenceAutoPanTickRepositionsOnce() {
        let (model, store) = sequenceModel()
        expectAutoPanTickRepositionsOnce(model, store)
    }

    @Test func sequenceSourceChangeRebuildsLayout() {
        let (model, store) = sequenceModel()
        expectSourceChangeRebuilds(model, store) { model.updateComparison(artifact: emptyArtifact, comparison: nil) }
    }
}
