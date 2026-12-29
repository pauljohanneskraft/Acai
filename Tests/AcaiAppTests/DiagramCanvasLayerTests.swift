import SwiftUI
import Testing
import AcaiCore
import AcaiRender
@testable import AcaiApp

/// Hosts the layers in a real SwiftUI graph and counts what they build.
@Suite("Diagram canvas layers")
@MainActor
struct DiagramCanvasLayerTests {
    private struct Box: Identifiable {
        let id: String
        let rect: CGRect
    }

    private final class Realisations {
        var ids: Set<String> = []

        func record(_ id: String) -> Color {
            ids.insert(id)
            return .clear
        }
    }

    /// 50 columns by 40 rows.
    private let boxes = (0..<2_000).map { index in
        Box(
            id: "\(index)",
            rect: CGRect(x: CGFloat(index % 50) * 300, y: CGFloat(index / 50) * 200, width: 200, height: 100)
        )
    }
    private let viewport = CanvasViewport(
        size: CGSize(width: 1000, height: 800), scale: 1, offset: CGPoint(x: -3000, y: -2000))

    private func render(_ view: some View) {
        _ = ImageRenderer(content: view.frame(width: 1000, height: 800)).cgImage
    }

    private func realisedIDs(dragging dragged: [String: CGPoint] = [:]) -> Set<String> {
        let realisations = Realisations()
        render(ZStack {
            DiagramNodeLayer(nodes: boxes, viewport: viewport, draggedIDs: dragged.keys, rect: \.rect) { box in
                realisations.record(box.id)
            }
        })
        return realisations.ids
    }

    @Test("Of 2,000 nodes, a 1,000×800 viewport realises only the visible ones and those in the margin")
    func onlyNodesNearTheViewportAreRealised() {
        let near = CGRect(x: 3000, y: 2000, width: 1000, height: 800)
            .insetBy(dx: -viewport.margin, dy: -viewport.margin)
        let expected = Set(boxes.filter { near.intersects($0.rect) }.map(\.id))

        #expect(realisedIDs() == expected)
        #expect(expected.count == 30)
    }

    @Test("A node being dragged stays realised off screen, so its gesture isn't cut short")
    func draggedNodeStaysRealised() {
        let extra = realisedIDs(dragging: ["0": .zero]).subtracting(realisedIDs())

        #expect(extra == ["0"])
    }

    @Test("The edge descriptions are built once per data change, however often the edge layer renders")
    func edgeDescriptionsAreBuiltOncePerDataChange() throws {
        let types = ["A", "B", "C"].map {
            TypeDeclaration(id: $0, name: $0, qualifiedName: $0, kind: .class, accessLevel: .public)
        }
        let viewModel = ClassDiagramViewModel(
            codebase: Codebase(name: "App", directoryPath: "/tmp/app"),
            artifact: CodeArtifact(
                metadata: .init(sourceLanguage: .swift), types: types,
                relationships: [Relationship(kind: .dependency, source: "A", target: "B")]
            )
        )
        func panAcrossTheEdges() {
            for step in 0..<3 {
                render(EdgeLayerHost(viewModel: viewModel, offset: CGPoint(x: step * 10, y: 0)))
            }
        }

        panAcrossTheEdges()
        #expect(viewModel.rotorPlanCache.buildCount == 1)

        viewModel.edges.append(
            GeneratedDiagramEdge(from: Relationship(kind: .dependency, source: "B", target: "C")))
        panAcrossTheEdges()
        #expect(viewModel.rotorPlanCache.buildCount == 2)
        #expect(viewModel.rotorPlan.drawnConnections.count == 2)
    }
}

private struct EdgeLayerHost: View {
    @ObservedObject var viewModel: ClassDiagramViewModel
    let offset: CGPoint
    @Namespace private var namespace

    var body: some View {
        DiagramEdgeLayer(
            edges: [], viewport: CanvasViewport(size: CGSize(width: 1000, height: 800), scale: 1, offset: offset),
            rotors: viewModel.rotorPlan, rotorNamespace: namespace
        )
    }
}
