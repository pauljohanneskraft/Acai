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
                render(EdgeLayerHost(viewModel: viewModel, viewport: CanvasViewport(
                    size: CGSize(width: 1000, height: 800), scale: 1, offset: CGPoint(x: step * 10, y: 0))))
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

    #if os(macOS)
    @Test("An edge that leaves the viewport is drawn past its bounds, where bars show the nodes too")
    func edgesAreDrawnPastTheViewport() throws {
        let viewport = CanvasViewport(size: CGSize(width: 100, height: 100), scale: 2, offset: CGPoint(x: 10, y: 0))
        let edge = RelationshipEdge(
            kind: .association,
            sourceRect: CGRect(x: 0, y: 20, width: 10, height: 10),
            targetRect: CGRect(x: 60, y: 20, width: 10, height: 10),
            strokeColor: .red)
        let viewModel = ClassDiagramViewModel(
            codebase: Codebase(name: "App", directoryPath: "/tmp/app"),
            artifact: CodeArtifact(metadata: .init(sourceLanguage: .swift)))
        let canvas = ZStack { EdgeLayerHost(viewModel: viewModel, viewport: viewport, edges: [edge]) }
            .scaleEffect(viewport.scale, anchor: .topLeading)
            .offset(x: viewport.offset.x, y: viewport.offset.y)
            .frame(width: 100, height: 100)
            .padding(100)
        // `ImageRenderer` doesn't clip a `Canvas` to its bounds; a hosted view does.
        let host = NSHostingView(rootView: canvas)
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let pixelsPerPoint = image.width / 300
        let context = try #require(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func isDrawn(x: Int, y: Int) -> Bool {
            bytes[(100 + y) * pixelsPerPoint * context.bytesPerRow + (100 + x) * pixelsPerPoint * 4 + 3] > 0
        }

        #expect(isDrawn(x: 60, y: 50), "inside the viewport")
        #expect(isDrawn(x: 115, y: 50), "past its trailing side")
        #expect(!isDrawn(x: 115, y: 80))
    }
    #endif
}

private struct EdgeLayerHost: View {
    @ObservedObject var viewModel: ClassDiagramViewModel
    let viewport: CanvasViewport
    var edges: [RelationshipEdge] = []
    @Namespace private var namespace

    var body: some View {
        DiagramEdgeLayer(
            edges: edges, viewport: viewport,
            rotors: viewModel.rotorPlan, rotorNamespace: namespace
        )
    }
}
