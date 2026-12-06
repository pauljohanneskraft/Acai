/// A canvas's diagram layout, kept until its graph, diagram or position overrides change.
@MainActor
final class DiagramLayoutStore<Layout> {
    private var cached: Layout?
    private(set) var buildCount = 0

    func layout(building build: () -> Layout) -> Layout {
        if let cached { return cached }
        let layout = build()
        cached = layout
        buildCount += 1
        return layout
    }

    func invalidate() {
        cached = nil
    }
}
