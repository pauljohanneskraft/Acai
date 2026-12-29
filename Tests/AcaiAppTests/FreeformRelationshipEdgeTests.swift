import CoreGraphics
import Testing
import AcaiRender
@testable import AcaiApp

@Suite("Freeform relationship edge")
struct FreeformRelationshipEdgeTests {
    private let source = CGRect(x: 0, y: 0, width: 100, height: 50)
    private let target = CGRect(x: 300, y: 0, width: 100, height: 50)

    @Test("A transition shows its own label, any other edge its text", arguments: [
        (FreeformDiagram.Edge.Transition(event: "submit"), "submit"), (nil, "uses")
    ])
    func labelComesFromTheTransitionFirst(transition: FreeformDiagram.Edge.Transition?, label: String) {
        var edge = FreeformDiagram.Edge(sourceNodeID: "a", targetNodeID: "b", kind: .composition, label: "uses")
        edge.transition = transition

        #expect(RelationshipEdge(edge, from: source, to: target)
            == RelationshipEdge(kind: .composition, sourceRect: source, targetRect: target, label: label))
    }
}
