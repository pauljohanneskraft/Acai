import CoreGraphics
import Testing
import AcaiCore
@testable import AcaiRender

@Suite("Relationship edge")
struct RelationshipEdgeTests {
    /// The line runs from (100, 25) to (300, 25).
    private func edge(
        kind: Relationship.Kind = .association, label: String? = nil, weight: Int = 1
    ) -> RelationshipEdge {
        RelationshipEdge(
            kind: kind, sourceRect: CGRect(x: 0, y: 0, width: 100, height: 50),
            targetRect: CGRect(x: 300, y: 0, width: 100, height: 50), label: label, weight: weight)
    }

    @Test("The line connects the facing borders of its two boxes")
    func lineRunsFromBorderToBorder() {
        #expect(edge().start == CGPoint(x: 100, y: 25))
        #expect(edge().end == CGPoint(x: 300, y: 25))
    }

    @Test("A diagonal line leaves through the side it crosses first")
    func diagonalLineLeavesThroughTheNearerSide() {
        let edge = RelationshipEdge(
            kind: .association, sourceRect: CGRect(x: 0, y: 0, width: 100, height: 50),
            targetRect: CGRect(x: 100, y: 100, width: 100, height: 50))

        #expect(edge.start == CGPoint(x: 75, y: 50))
        #expect(edge.end == CGPoint(x: 125, y: 100))
    }

    @Test("Two boxes with one centre have no direction to draw in")
    func concentricBoxesMeetAtTheirCentre() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 50)
        let edge = RelationshipEdge(kind: .association, sourceRect: rect, targetRect: rect)

        #expect(edge.start == CGPoint(x: 50, y: 25))
        #expect(edge.end == edge.start)
    }

    @Test("A heavier edge is thicker, up to three times", arguments: [(1, 1.5), (3, 2.55), (40, 4.5)])
    func weightThickensTheLine(weight: Int, width: CGFloat) {
        #expect(abs(edge(weight: weight).strokeStyle.lineWidth - width) < 0.001)
    }

    @Test("A tap close to the line or on the label hits the edge; one beside it doesn't")
    func tapsNearTheLineHit() {
        let labelled = edge(label: "submit").hitPath(lineWidth: 8)

        #expect(edge().hitPath(lineWidth: 8).contains(CGPoint(x: 150, y: 28)))
        #expect(!edge().hitPath(lineWidth: 8).contains(CGPoint(x: 150, y: 32)))
        #expect(labelled.contains(CGPoint(x: 200, y: 14)))
        #expect(!edge().hitPath(lineWidth: 8).contains(CGPoint(x: 200, y: 14)))
        #expect(labelled.contains(CGPoint(x: 200, y: 22)))
    }

    @Test("Each kind draws its line and its UML decoration", arguments: [
        (Relationship.Kind.inheritance, 3), (.conformance, 3), (.extension, 3), (.composition, 3), (.aggregation, 3),
        (.association, 2), (.dependency, 2), (.nesting, 2)
    ])
    func everyKindIsDecorated(kind: Relationship.Kind, marks: Int) {
        #expect(RelationshipEdgeDrawing(edge(kind: kind), palette: .light).marks.count == marks)
    }
}
