import SwiftUI

/// A segmented tab picker above the selected tab's content, on the platform's sidebar background.
struct TabbedSidebar<Tab: Hashable, Labels: View, Content: View>: View {
    @Binding var tab: Tab
    @ViewBuilder let labels: () -> Labels
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: .zero) {
            Picker("", selection: $tab) { labels() }
                .pickerStyle(.segmented)
                .padding(.spacingS)

            Divider()

            content()
        }
        .background {
            #if os(macOS)
            Color(nsColor: .controlBackgroundColor)
            #else
            Color(uiColor: .secondarySystemBackground)
            #endif
        }
    }
}
