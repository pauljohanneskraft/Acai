import SwiftUI

// MARK: - Sidebar (Catalog + Inspector)

/// Split from `FreeformDiagramView.swift` only to stay under `type_body_length`.
extension FreeformDiagramView {
    var sidebarContent: some View {
        TabbedSidebar(tab: $sidebarTab) {
            Text(.app("View.FreeformDiagramView.Catalog")).tag(SidebarTab.catalog)
            Text(.app("View.FreeformDiagramView.Inspector")).tag(SidebarTab.inspector)
        } content: {
            switch sidebarTab {
            case .catalog:
                FreeformDiagramCatalog(viewModel: viewModel)
            case .inspector:
                FreeformDiagramInspector(
                    viewModel: viewModel,
                    isEditingText: $isEditingText,
                    showDeleteConfirmation: $showDeleteConfirmation
                )
            }
        }
    }
}
