import SwiftUI
import AcaiDiagram
import AcaiDiff
import AcaiQuality

/// Package Diagram's sidebar: a Settings tab (Export actions moved off the toolbar) plus
/// the selection-scoped Inspector (`PackageDiagramInspector`). Package Diagram has no entry-point/
/// scope configuration of its own (it always spans every build module) — the selector `filter` is
/// its first real configuration option, unlike Call Graph, which also folds its "Configure Scope"
/// sheet in here.
struct PackageDiagramSidebar: View {
    let diagram: PackageDiagram
    let selectedNodeIDs: Set<String>
    @Binding var filter: AcaiQuality.Selector?
    let codebaseID: UUID
    @Binding var tab: DiagramSidebarTab
    let onSelect: (String) -> Void
    let onSaveAsFreeform: () -> Void
    let onExportImage: () -> Void
    /// `nil` for every id when the diagram isn't in delta mode.
    var deltaStatus: (String) -> DeltaStatus? = { _ in nil }

    @EnvironmentObject private var model: ProjectBrowserViewModel

    var body: some View {
        DiagramSidebar(tab: $tab) {
            settingsContent
        } inspector: {
            PackageDiagramInspector(
                diagram: diagram, selectedNodeIDs: selectedNodeIDs, onSelect: onSelect, deltaStatus: deltaStatus
            )
        }
    }

    private var settingsContent: some View {
        Form {
            DiagramFilterSection(
                filter: $filter,
                projectID: model.projectID(for: codebaseID) ?? codebaseID
            )

            DiagramExportSection(onSaveAsFreeform: onSaveAsFreeform, onExportImage: onExportImage)
        }
        .formStyle(.grouped)
    }
}
