import SwiftUI

/// What every layout-backed diagram's toolbar and sidebar do with its canvas.
@MainActor
struct LayoutBackedCanvasActions<Model: LayoutBackedCanvas & DiagramImageExporting> {
    let browser: ProjectBrowserViewModel
    let diagram: GeneratedDiagram
    let model: Model
    @Binding var scale: CGFloat
    @Binding var offset: CGPoint
    /// A binding, so an action stored before the first layout still fits to the real viewport.
    @Binding var viewportSize: CGSize

    func savePositions() {
        browser.diagrams.updatePositions(
            diagramID: diagram.id,
            positions: model.positionOverrides,
            scale: scale,
            offset: offset
        )
    }

    func fitToView() {
        guard let fit = FitToView(
            nodeIDs: model.allNodeIDs,
            rect: { model.fitRect(for: $0) },
            viewport: viewportSize
        ).transform else { return }
        scale = fit.scale
        offset = fit.offset
        savePositions()
    }

    func exportImage() {
        browser.exportImage(named: diagram.name, using: model)
    }

    /// Passes every node's position, not only the dragged ones, so the copy looks like the original.
    func saveAsFreeform() {
        browser.saveAsFreeformDiagram(
            id: diagram.id,
            positions: model.nodePositions,
            scale: scale,
            offset: offset
        )
    }
}
