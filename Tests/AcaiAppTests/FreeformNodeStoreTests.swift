import CoreGraphics
import Foundation
import SwiftUI
import Testing
import AcaiCore
@testable import AcaiApp

@Suite("Freeform Node Store")
@MainActor
struct FreeformNodeStoreTests {

    private func makeNodes(_ count: Int) -> [FreeformDiagram.Node] {
        (0..<count).map { index in
            FreeformDiagram.Node(
                id: "n\(index)",
                name: "N\(index)",
                content: FreeformDiagram.Node.Content.makeDefault(for: .type(.class)),
                positionX: Double(index * 10),
                positionY: Double(index * 20)
            )
        }
    }

    private func makeEdges(_ count: Int, over nodes: [FreeformDiagram.Node]) -> [FreeformDiagram.Edge] {
        (0..<count).map { index in
            FreeformDiagram.Edge(
                id: "e\(index)",
                sourceNodeID: nodes[index % nodes.count].id,
                targetNodeID: nodes[(index + 1) % nodes.count].id,
                kind: .association
            )
        }
    }

    private func makeViewModel(nodeCount: Int) -> FreeformDiagramViewModel {
        let viewModel = FreeformDiagramViewModel()
        let nodes = makeNodes(nodeCount)
        viewModel.nodes = nodes
        viewModel.edges = makeEdges(1_000, over: Array(nodes.prefix(1_000)))
        return viewModel
    }

    private func drawEveryEdge(of viewModel: FreeformDiagramViewModel) {
        for edge in viewModel.edges {
            _ = viewModel.nodeRect(edge.sourceNodeID)
            _ = viewModel.nodeRect(edge.targetNodeID)
        }
    }

    @Test("Drawing every edge costs two indexed lookups per edge and one index build")
    func drawingEveryEdgeCostsTwoLookupsPerEdge() {
        let viewModel = makeViewModel(nodeCount: 1_000)
        drawEveryEdge(of: viewModel)
        #expect(viewModel.edges.count == 1_000)
        #expect(viewModel.nodeStore.lookupCount == viewModel.edges.count * 2)
        #expect(viewModel.nodeStore.buildCount == 1)
    }

    @Test("The lookup count does not grow with the number of nodes")
    func lookupCountDoesNotGrowWithNodeCount() {
        let small = makeViewModel(nodeCount: 1_000)
        let large = makeViewModel(nodeCount: 4_000)
        drawEveryEdge(of: small)
        drawEveryEdge(of: large)
        #expect(small.nodeStore.lookupCount == large.nodeStore.lookupCount)
        #expect(large.nodeStore.buildCount == 1)
    }

    @Test("Dragging the whole selection rebuilds the index once per drag step, not once per node")
    func draggingTheSelectionRebuildsTheIndexOnce() {
        let viewModel = makeViewModel(nodeCount: 1_000)
        viewModel.selectAll()
        let starts = viewModel.selectedNodePositions
        let builds = viewModel.nodeStore.buildCount
        for step in 1...3 {
            viewModel.moveSelection(from: starts, by: CGSize(width: step, height: step))
            drawEveryEdge(of: viewModel)
        }
        #expect(viewModel.nodeStore.buildCount == builds + 3)
        #expect(viewModel.nodePosition("n999") == CGPoint(x: 9_993, y: 19_983))
    }

    @Test("The store resolves every id to its offset, and nothing for an unknown id")
    func storeResolvesEveryOffset() {
        let store = FreeformNodeStore()
        let nodes = makeNodes(3)
        #expect(store.index(of: "n0", in: nodes) == 0)
        #expect(store.index(of: "n2", in: nodes) == 2)
        #expect(store.index(of: "absent", in: nodes) == nil)
    }

    @Test("A duplicated id resolves to its first offset, as a scan did")
    func duplicatedIDResolvesToTheFirstOffset() {
        let store = FreeformNodeStore()
        var nodes = makeNodes(3)
        nodes[2].id = nodes[0].id
        #expect(store.index(of: nodes[0].id, in: nodes) == 0)
    }

    @Test("A node added after a lookup is still found")
    func nodeAddedAfterALookupIsFound() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(2)
        #expect(viewModel.nodePosition("n1") == CGPoint(x: 10, y: 20))
        viewModel.addNode(kind: .type(.class), name: "Added", at: CGPoint(x: 7, y: 9))
        #expect(viewModel.nodePosition(viewModel.nodes[2].id) == CGPoint(x: 7, y: 9))
    }

    @Test("A node removed after a lookup is no longer found")
    func nodeRemovedAfterALookupIsNotFound() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(3)
        #expect(viewModel.node("n1") != nil)
        viewModel.removeNode("n1")
        #expect(viewModel.node("n1") == nil)
        #expect(viewModel.node("n2") != nil)
    }

    @Test("A node still resolves to itself after an earlier node is removed")
    func removingAnEarlierNodeDoesNotShiftLaterLookups() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(3)
        #expect(viewModel.node("n2")?.name == "N2")
        viewModel.removeNode("n0")
        #expect(viewModel.node("n1")?.name == "N1")
        #expect(viewModel.nodePosition("n1") == CGPoint(x: 10, y: 20))
    }

    @Test("An unknown node still rects to the default size centred on the origin")
    func unknownNodeKeepsTheDefaultRect() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(2)
        #expect(viewModel.nodeRect("absent") == CGRect(x: -60, y: -30, width: 120, height: 60))
    }

    @Test("A node's rect is centred on its position")
    func nodeRectIsCentredOnItsPosition() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(2)
        let size = viewModel.nodeSize("n1")
        #expect(viewModel.nodeRect("n1") == CGRect(
            x: 10 - size.width / 2, y: 20 - size.height / 2, width: size.width, height: size.height
        ))
    }

    @Test("A size is predicted once per name and content, however often the node moves")
    func sizesArePredictedOncePerContent() {
        let store = FreeformNodeStore()
        var node = makeNodes(1)[0]
        var measurements = 0
        func predict() -> CGSize {
            store.predictedSize(of: node) {
                measurements += 1
                return CGSize(width: measurements, height: 1)
            }
        }

        _ = predict()
        node.positionX += 50
        store.invalidate()
        #expect(predict().width == 1)

        node.name = "Renamed"
        #expect(predict().width == 2)
        node.content = .note(text: "Text")
        #expect(predict().width == 3)
        store.forgetPredictedSizes()
        #expect(predict().width == 4)
    }

    @Test("A measurement that confirms the predicted size keeps the reading order")
    func confirmedSizesKeepTheRotorPlan() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(2)
        _ = viewModel.rotorPlan
        let size = viewModel.nodeSize("n0")

        viewModel.updateMeasuredSizes(["n0": CGSize(width: size.width - 1, height: size.height)])
        _ = viewModel.rotorPlan
        #expect(viewModel.rotorPlanCache.buildCount == 1)

        viewModel.updateMeasuredSizes(["n0": CGSize(width: size.width + 50, height: size.height)])
        _ = viewModel.rotorPlan
        #expect(viewModel.rotorPlanCache.buildCount == 2)
        #expect(viewModel.nodeSize("n0").width == size.width + 50)
    }

    @Test("Larger text makes the unrendered boxes larger")
    func largerTextGrowsPredictedSizes() {
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = makeNodes(1)
        let size = viewModel.nodeSize("n0")

        viewModel.updateDynamicTypeSize(.accessibility3)

        #expect(viewModel.nodeSize("n0").height > size.height * 1.5)
    }
    #if canImport(AppKit)
    @Test("A box that was never on the canvas has the size it renders at", arguments: [
        FreeformDiagram.Node.Content.actor, .useCase, .component, .deploymentNode, .database, .artifact, .entity,
        .method, .note(text: String(repeating: "word ", count: 40)), .note(text: "one\ntwo\nthree\nfour")
    ], [DynamicTypeSize.large, .accessibility3])
    func unrenderedBoxesHaveTheirRenderedSize(content: FreeformDiagram.Node.Content, typeSize: DynamicTypeSize) {
        let node = FreeformDiagram.Node(id: "n", name: "OrderService", content: content, positionX: 0, positionY: 0)
        let viewModel = FreeformDiagramViewModel()
        viewModel.nodes = [node]
        viewModel.updateDynamicTypeSize(typeSize)
        let box = FreeformNodeView(node: node, isSelected: false).fixedSize().dynamicTypeSize(typeSize)
        let rendered = NSHostingView(rootView: box).fittingSize
        let size = viewModel.nodeSize("n")

        #expect(abs(size.width - rendered.width) <= 2, "computed \(size), rendered \(rendered)")
        #expect(abs(size.height - rendered.height) <= 2, "computed \(size), rendered \(rendered)")
    }
    #endif
}
