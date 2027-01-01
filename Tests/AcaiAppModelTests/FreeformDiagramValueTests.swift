import Foundation
import Testing
import AcaiCore
import AcaiDiagram
import AcaiAppModel

@Suite("FreeformDiagram values")
struct FreeformDiagramValueTests {
    private let memberID = UUID()

    private var member: FreeformDiagram.Node.Member {
        .init(
            id: memberID, name: "run", type: "Int", accessLevel: .private, isStatic: true, isAbstract: true,
            parameters: "old: Int", structuredParameters: [.init(name: "input", type: "Int")]
        )
    }

    @Test func aMemberKeepsEveryValue() {
        var expected = FreeformDiagram.Node.Member(name: "run")
        expected.id = memberID
        expected.type = "Int"
        expected.accessLevel = .private
        expected.isStatic = true
        expected.isAbstract = true
        expected.parameters = "old: Int"
        expected.structuredParameters = [.init(name: "input", type: "Int")]
        #expect(member == expected)
    }

    @Test func aNodeKeepsEveryValue() {
        var expected = FreeformDiagram.Node(name: "N", content: .actor)
        expected.id = "n"
        expected.positionX = 1
        expected.positionY = 2
        expected.width = 3
        expected.height = 4
        expected.drawOrder = 5
        let node = FreeformDiagram.Node(
            id: "n", name: "N", content: .actor, positionX: 1, positionY: 2, width: 3, height: 4, drawOrder: 5)
        #expect(node == expected)
    }

    @Test func nodeContentsKeepEveryValue() {
        let enumCase = FreeformDiagram.Node.EnumCase(name: "on")
        var expected = FreeformDiagram.Node.TypeContent(typeKind: .enum)
        expected.stereotype = "entity"
        expected.properties = [member]
        expected.methods = [member]
        expected.enumCases = [enumCase]
        expected.genericParameters = ["T"]
        let content = FreeformDiagram.Node.TypeContent(
            typeKind: .enum, stereotype: "entity", properties: [member], methods: [member],
            enumCases: [enumCase], genericParameters: ["T"]
        )
        #expect(content == expected)

        let operands = [SequenceDiagram.Fragment.Operand(firstOrder: 2, lastOrder: 3)]
        let fragment = FreeformDiagram.Node.FragmentContent(kind: .alt, operands: operands)
        #expect(fragment.kind == .alt)
        #expect(fragment.operands == operands)
    }

    @Test func anEdgeAndItsTransitionKeepEveryValue() {
        var expected = FreeformDiagram.Edge(sourceNodeID: "a", targetNodeID: "b", kind: .dependency)
        expected.id = "e"
        expected.label = "uses"
        expected.messageOrder = 1
        expected.messageKind = .return
        let edge = FreeformDiagram.Edge(
            id: "e", sourceNodeID: "a", targetNodeID: "b", kind: .dependency, label: "uses",
            messageOrder: 1, messageKind: .return)
        #expect(edge == expected)

        let transition = FreeformDiagram.Edge.Transition(event: "tap", guardCondition: "ready", action: "go")
        #expect(transition.label == "tap [ready] / go")
    }

    @Test func aDiagramRoundTrips() throws {
        let node = FreeformDiagram.Node(name: "N", content: .type(.init(typeKind: .class, methods: [member])))
        var diagram = FreeformDiagram(name: "D", nodes: [node], canvasScale: 2, canvasOffsetX: 3, canvasOffsetY: 4)
        diagram.saveCheckpoint(named: "First")
        #expect(diagram.canvasScale == 2)
        #expect(diagram.canvasOffsetX == 3)
        #expect(diagram.canvasOffsetY == 4)

        let decoded = try JSONDecoder().decode(FreeformDiagram.self, from: JSONEncoder().encode(diagram))

        #expect(decoded == diagram)
    }
}
