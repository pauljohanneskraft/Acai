@MainActor
final class DiagramLayoutStore<Layout> {
    private var cached: Layout?
    private var hasMovedNodes = false
    private(set) var buildCount = 0
    private(set) var repositionCount = 0

    func layout(building build: () -> Layout, repositioning reposition: (Layout) -> Layout) -> Layout {
        if let cached, !hasMovedNodes { return cached }
        let layout: Layout
        if let cached {
            layout = reposition(cached)
            repositionCount += 1
        } else {
            layout = build()
            buildCount += 1
        }
        cached = layout
        hasMovedNodes = false
        return layout
    }

    func invalidate() {
        cached = nil
    }

    func invalidatePositions() {
        hasMovedNodes = true
    }
}
