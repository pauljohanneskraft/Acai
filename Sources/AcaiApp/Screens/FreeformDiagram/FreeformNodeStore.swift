import Foundation

/// Resolves a freeform node id to its offset in the node array, injected so a test can count lookups.
@MainActor
protocol FreeformNodeStoring: AnyObject {
    /// Drops the map; the next lookup rebuilds it from the array it is handed.
    func invalidate()

    func index(of nodeID: String, in nodes: [FreeformDiagram.Node]) -> Int?
}

/// Rebuilds its map once per node-array change, so a lookup is a dictionary hit and not a scan.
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
