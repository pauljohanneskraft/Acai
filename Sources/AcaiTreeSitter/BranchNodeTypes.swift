/// The grammar node types that count as decisions for cyclomatic complexity.
public struct BranchNodeTypes: Sendable {
    let decisions: Set<String>

    /// A decision with a child of one of these types is a `default`/`else` arm and does not count.
    let fallbackMarkers: [String: Set<String>]

    public init(decisions: Set<String>, fallbackMarkers: [String: Set<String>] = [:]) {
        self.decisions = decisions
        self.fallbackMarkers = fallbackMarkers
    }

    func isFallback(_ node: Node) -> Bool {
        guard !fallbackMarkers.isEmpty, let markers = node.nodeType.flatMap({ fallbackMarkers[$0] }) else {
            return false
        }
        return (0..<node.childCount).contains { node.child(at: $0)?.nodeType.map(markers.contains) ?? false }
    }
}
