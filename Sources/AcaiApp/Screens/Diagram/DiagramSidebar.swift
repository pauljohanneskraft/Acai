import SwiftUI

enum DiagramSidebarTab {
    case settings, inspector
}

/// The Settings/Inspector sidebar of every generated diagram.
struct DiagramSidebar<SettingsTab: View, InspectorTab: View>: View {
    @Binding var tab: DiagramSidebarTab
    @ViewBuilder let settings: () -> SettingsTab
    @ViewBuilder let inspector: () -> InspectorTab

    var body: some View {
        TabbedSidebar(tab: $tab) {
            Text(.app("View.DiagramSidebar.Settings")).tag(DiagramSidebarTab.settings)
            Text(.app("View.DiagramSidebar.Inspector")).tag(DiagramSidebarTab.inspector)
        } content: {
            switch tab {
            case .settings:
                settings()
                    .accessibilityIdentifier("diagram.sidebarContent.settings")
            case .inspector:
                inspector()
                    .accessibilityIdentifier("diagram.sidebarContent.inspector")
            }
        }
    }
}
