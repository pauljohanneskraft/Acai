import CoreGraphics
import AcaiRender

/// The part of a canvas on screen.
struct CanvasViewport: Equatable {
    let size: CGSize
    let scale: CGFloat
    let offset: CGPoint
    /// Screen points around the viewport whose elements are kept ready, so a pan doesn't uncover blanks.
    var margin: CGFloat = 200

    /// In canvas coordinates.
    var visibleRect: CGRect {
        guard scale > 0 else { return .zero }
        return CGRect(
            x: -offset.x / scale, y: -offset.y / scale, width: size.width / scale, height: size.height / scale)
    }

    func realises(_ rect: CGRect) -> Bool {
        guard scale > 0 else { return false }
        return visibleRect.insetBy(dx: -margin / scale, dy: -margin / scale).intersects(rect)
    }

    func realises(_ edge: RelationshipEdge) -> Bool {
        realises(edge.sourceRect.union(edge.targetRect))
    }
}
