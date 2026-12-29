import SwiftUI

/// `InfiniteCanvas` pre-wired with the standard diagram interactions (marquee → select,
/// background tap → clear, auto-pan → move selection). Each diagram view supplies only its
/// scale/offset bindings, the active-drag location for edge auto-pan, and its node/edge content.
struct PannableCanvas<Model: CanvasInteraction, Content: View>: View {
    @ObservedObject var model: Model
    @Binding var scale: CGFloat
    @Binding var offset: CGPoint
    /// Canvas-space location of the node under the pointer during a drag, for edge auto-pan.
    /// `nil` when no drag is in progress.
    var activeDragCanvasLocation: CGPoint?
    var autoPanController: EdgeAutoPanController
    /// Forwarded straight through to `InfiniteCanvas`.
    var onViewportSizeChange: ((CGSize) -> Void)?
    /// Overrides the default background-tap behavior (`model.clearSelection()`) — e.g. Freeform's
    /// point-and-place insertion, where a tap should commit a pending placement instead of clearing
    /// the selection while one is in progress. `nil` (every other diagram type) keeps today's default.
    var onBackgroundTap: (() -> Void)?
    @ViewBuilder var content: (CanvasViewport) -> Content

    var body: some View {
        InfiniteCanvas(
            scale: $scale,
            offset: $offset,
            onSelectionRect: { rect in
                model.selectNodes(in: rect)
            },
            onBackgroundTap: {
                if let onBackgroundTap {
                    onBackgroundTap()
                } else {
                    model.clearSelection()
                }
            },
            autoPanDragLocation: activeDragCanvasLocation,
            onAutoPanDelta: { delta in
                model.moveSelection(from: model.selectedNodePositions, by: delta)
            },
            autoPanController: autoPanController,
            onViewportSizeChange: onViewportSizeChange,
            content: content
        )
    }
}
