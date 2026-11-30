import Foundation

/// Resolves a freeform node id to its position in the node array. Injected into
/// ``FreeformDiagramViewModel`` so a test can count every lookup the canvas makes.
@MainActor
protocol FreeformNodeStoring: AnyObject {
    /// Drops what is held; the next lookup rebuilds it from the array it is handed.
    func invalidate()

    func index(of nodeID: String, in nodes: [FreeformDiagram.Node]) -> Int?
}

/// Rebuilds its id-to-offset map once per node-array change, so a lookup is a dictionary hit
/// rather than a scan that copies `Node` structs as it goes.
@MainActor
final class FreeformNodeStore: FreeformNodeStoring {
    private var offsets: [String: Int]?

    func invalidate() {
        offsets = nil
    }

    func index(of nodeID: String, in nodes: [FreeformDiagram.Node]) -> Int? {
        if offsets == nil {
            offsets = Dictionary(
                nodes.enumerated().map { ($0.element.id, $0.offset) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        return offsets?[nodeID]
    }
}
