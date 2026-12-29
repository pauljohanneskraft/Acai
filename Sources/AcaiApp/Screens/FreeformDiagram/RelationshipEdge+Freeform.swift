import CoreGraphics
import AcaiRender

extension RelationshipEdge {
    /// A transition is labelled `event [guard] / action`, any other edge with its own text.
    init(_ edge: FreeformDiagram.Edge, from sourceRect: CGRect, to targetRect: CGRect) {
        self.init(
            kind: edge.kind, sourceRect: sourceRect, targetRect: targetRect,
            label: edge.transition?.label ?? edge.label)
    }
}
