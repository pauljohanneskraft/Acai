import Foundation

@MainActor
final class FreeformNodeStore {
    private var offsets: [String: Int]?
    private(set) var buildCount = 0
    private(set) var lookupCount = 0

    func invalidate() {
        offsets = nil
    }

    func index(of nodeID: String, in nodes: [FreeformDiagram.Node]) -> Int? {
        lookupCount += 1
        if offsets == nil {
            offsets = Dictionary(
                nodes.enumerated().map { ($0.element.id, $0.offset) },
                uniquingKeysWith: { first, _ in first }
            )
            buildCount += 1
        }
        return offsets?[nodeID]
    }
}
