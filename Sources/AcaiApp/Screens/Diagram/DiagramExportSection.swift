import SwiftUI

struct DiagramExportSection: View {
    var isDisabled = false
    let onSaveAsFreeform: () -> Void
    let onExportImage: () -> Void

    var body: some View {
        Section(.app("View.DiagramExportSection.Export")) {
            Button(action: onSaveAsFreeform) {
                Label(.app("View.DiagramExportSection.SaveFreeform"), systemImage: "document.on.document")
            }
            .help(.app("View.DiagramExportSection.SaveCopyEditableFreeform"))
            .disabled(isDisabled)
            .accessibilityIdentifier("diagram.saveAsFreeformButton")
            Button(action: onExportImage) {
                Label(.app("View.DiagramExportSection.ExportImage"), systemImage: "photo")
            }
            .help(.app("View.DiagramExportSection.ExportDiagramImage"))
            .disabled(isDisabled)
            .accessibilityIdentifier("diagram.exportImageButton")
        }
    }
}
