import Foundation

@MainActor
final class FreeformNodeStore {
    private struct Prediction {
        let name: String
        let content: FreeformDiagram.Node.Content
        let size: CGSize
    }

    private var offsets: [String: Int]?
    private var predictions: [String: Prediction] = [:]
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

    /// Outlives `invalidate()`: moving a node changes neither its name nor its content.
    func predictedSize(of node: FreeformDiagram.Node, measuring measure: () -> CGSize) -> CGSize {
        if let known = predictions[node.id], known.name == node.name, known.content == node.content {
            return known.size
        }
        let size = measure()
        predictions[node.id] = Prediction(name: node.name, content: node.content, size: size)
        return size
    }

    func forgetPredictedSizes() {
        predictions = [:]
    }
}
