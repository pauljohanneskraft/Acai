import SwiftUI

/// An inspector column, or a sheet at compact width, where `.inspector` shows no toolbar to close it from.
struct DiagramInspectorPresentation<Inspector: View>: ViewModifier {
    @Binding var isPresented: Bool
    let title: Text
    @ViewBuilder let inspector: () -> Inspector

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            content.sheet(isPresented: $isPresented) { sheet }
        } else {
            column(beside: content)
        }
        #else
        column(beside: content)
        #endif
    }

    private func column(beside content: Content) -> some View {
        content.inspector(isPresented: $isPresented) {
            inspector()
                .inspectorColumnWidth(min: 240, ideal: 300, max: 380)
        }
    }

    #if os(iOS)
    private var sheet: some View {
        NavigationStack {
            inspector()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.app("View.DiagramInspectorPresentation.Done")) { isPresented = false }
                            .accessibilityIdentifier("diagram.sidebarDoneButton")
                    }
                }
        }
    }
    #endif
}

extension View {
    /// `title` names the compact-width sheet.
    func diagramInspector<Inspector: View>(
        isPresented: Binding<Bool>, title: Text, @ViewBuilder content: @escaping () -> Inspector
    ) -> some View {
        modifier(DiagramInspectorPresentation(isPresented: isPresented, title: title, inspector: content))
    }
}
