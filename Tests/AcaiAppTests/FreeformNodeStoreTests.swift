import CoreGraphics
import Foundation
import Testing
import AcaiCore
@testable import AcaiApp

/// Pins the cost of the freeform edge layer's lookups, which resolve two node rects per edge.
@Suite("Freeform Node Store")
@MainActor
struct FreeformNodeStoreTests {

    /// Indexes as ``FreeformNodeStore`` does, counting lookups and index builds separately.
    @MainActor
    final class CountingNodeStore: FreeformNodeStoring {
        private var offsets: [String: Int]?
        private(set) var lookups = 0
        private(set) var indexBuilds = 0

        func invalidate() {
            offsets = nil
        }

        func index(of nodeID: String, in nodes: [FreeformDiagram.Node]) -> Int? {
            lookups += 1
            if offsets == nil {
                indexBuilds += 1
                offsets = Dictionary(
                    nodes.enumerated().map { ($0.element.id, $0.offset) },
                    uniquingKeysWith: { first, _ in first }
                )
            }
            return offsets?[nodeID]
        }
    }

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

    /// Drives the edge layer's lookups for all 1,000 edges of a diagram of `nodeCount` nodes.
    private func lookupsDrawingEveryEdge(nodeCount: Int) -> (lookups: Int, indexBuilds: Int, edges: Int) {
        let store = CountingNodeStore()
        let viewModel = FreeformDiagramViewModel(nodeStore: store)
        let nodes = makeNodes(nodeCount)
        viewModel.nodes = nodes
        viewModel.edges = makeEdges(1_000, over: Array(nodes.prefix(1_000)))
        for edge in viewModel.edges {
            _ = viewModel.nodeRect(edge.sourceNodeID)
            _ = viewModel.nodeRect(edge.targetNodeID)
        }
        return (store.lookups, store.indexBuilds, viewModel.edges.count)
    }

    @Test("Drawing every edge costs two lookups per edge and one index build")
    func drawingEveryEdgeCostsTwoLookupsPerEdge() {
        let drawn = lookupsDrawingEveryEdge(nodeCount: 1_000)
        #expect(drawn.edges == 1_000)
        #expect(drawn.lookups == drawn.edges * 2)
        #expect(drawn.indexBuilds == 1)
    }

    @Test("The lookup count does not grow with the number of nodes")
    func lookupCountDoesNotGrowWithNodeCount() {
        let small = lookupsDrawingEveryEdge(nodeCount: 1_000)
        let large = lookupsDrawingEveryEdge(nodeCount: 4_000)
        #expect(small.lookups == large.lookups)
        #expect(small.indexBuilds == large.indexBuilds)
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

    /// Removing an earlier node shifts every later offset, so a stale map answers with the wrong node.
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
}
