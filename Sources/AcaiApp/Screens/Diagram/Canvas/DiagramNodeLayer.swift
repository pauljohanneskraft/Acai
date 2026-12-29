import SwiftUI

/// A canvas's nodes, of which only those in or near the viewport exist as views.
struct DiagramNodeLayer<Node: Identifiable, Content: View>: View where Node.ID == String {
    let nodes: [Node]
    let viewport: CanvasViewport
    /// Nodes that stay realised off screen: removing a dragged node's view would cut its gesture short.
    let draggedIDs: Dictionary<String, CGPoint>.Keys
    let rect: (Node) -> CGRect?
    @ViewBuilder let content: (Node) -> Content

    private var realisedNodes: [Node] {
        nodes.filter { node in
            draggedIDs.contains(node.id) || rect(node).map(viewport.realises) == true
        }
    }

    var body: some View {
        ForEach(realisedNodes, content: content)
    }
}
