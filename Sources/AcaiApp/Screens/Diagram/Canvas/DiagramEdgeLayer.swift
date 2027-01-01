import SwiftUI
import AcaiRender

/// A canvas's edges in one drawing, with one VoiceOver element per connection the plan asks this layer to expose.
struct DiagramEdgeLayer: View {
    let edges: [RelationshipEdge]
    let viewport: CanvasViewport
    let rotors: DiagramRotorPlan
    let rotorNamespace: Namespace.ID
    /// Activates the connection with the given rotor id; `nil` when the edges can't be selected.
    var onActivate: ((String) -> Void)?

    var body: some View {
        RelationshipEdgeCanvas(
            edges: edges.filter(viewport.realises), scale: viewport.scale,
            offset: CGPoint(x: viewport.offset.x + viewport.margin, y: viewport.offset.y + viewport.margin)
        )
        // A `Canvas` clips to its bounds, but the nodes also show under bars, outside the viewport.
        .padding(-viewport.margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // The canvas around this layer scales and offsets it; undoing that keeps the drawing viewport-sized.
        .scaleEffect(viewport.scale > 0 ? 1 / viewport.scale : 1, anchor: .topLeading)
        .offset(x: viewport.visibleRect.minX, y: viewport.visibleRect.minY)

        if !rotors.drawnConnections.isEmpty {
            DiagramEdgeAccessibilityLayer(
                connections: rotors.drawnConnections, rotorNamespace: rotorNamespace, onActivate: onActivate
            )
            .equatable()
            .accessibilitySortPriority(rotors.sortPriority(of: rotors.drawnConnections[0].id))
        }
    }
}

/// Equatable, so panning, selecting and dragging don't build the elements again.
private struct DiagramEdgeAccessibilityLayer: View, Equatable {
    private struct ElementsShape: Shape {
        let frames: [CGRect]

        nonisolated func path(in rect: CGRect) -> Path {
            Path { $0.addRects(frames) }
        }
    }

    let connections: [DiagramRotorPlan.Element]
    let rotorNamespace: Namespace.ID
    let onActivate: ((String) -> Void)?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.connections == rhs.connections && lhs.rotorNamespace == rhs.rotorNamespace
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityChildren {
                ZStack {
                    ForEach(Array(connections.enumerated()), id: \.element.id) { index, connection in
                        element(for: connection)
                            .accessibilitySortPriority(-Double(index + 1))
                    }
                }
            }
            // The layer spans the whole canvas, so without this it hides the controls floating above from VoiceOver.
            .contentShape(.accessibility, ElementsShape(frames: connections.map(\.frame)))
    }

    /// A line has no area for VoiceOver to focus on, so an edge is a square at its midpoint.
    private func element(for connection: DiagramRotorPlan.Element) -> some View {
        Color.clear
            .frame(width: connection.frame.width, height: connection.frame.height)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: connection.label))
            .accessibilityIdentifier(connection.identifier ?? "")
            .if(onActivate != nil) { view in
                view.accessibilityAction { onActivate?(connection.id) }
            }
            .accessibilityRotorEntry(id: connection.id, in: rotorNamespace)
            .position(x: connection.frame.midX, y: connection.frame.midY)
    }
}

/// Takes the taps that land on an edge; everywhere else they reach the nodes below.
struct RelationshipEdgeTapLayer: View {
    let edges: [RelationshipEdge]
    /// The index of the tapped edge, and how many taps it took.
    let onTap: (_ index: Int, _ count: Int) -> Void

    private struct HitShape: Shape {
        nonisolated static let lineWidth: CGFloat = 8
        let edges: [RelationshipEdge]

        func path(in rect: CGRect) -> Path {
            edges.reduce(into: Path()) { $0.addPath($1.hitPath(lineWidth: Self.lineWidth)) }
        }
    }

    var body: some View {
        Color.clear
            .contentShape(HitShape(edges: edges))
            .accessibilityHidden(true)
            .onTapGesture(count: 2) { location in handleTap(at: location, count: 2) }
            .onTapGesture(count: 1) { location in handleTap(at: location, count: 1) }
    }

    private func handleTap(at location: CGPoint, count: Int) {
        // The last edge is drawn on top.
        guard let index = edges.lastIndex(where: {
            $0.hitPath(lineWidth: HitShape.lineWidth).contains(location)
        }) else { return }
        onTap(index, count)
    }
}
