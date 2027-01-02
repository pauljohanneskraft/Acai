@_exported import SwiftTreeSitter

public extension Node {
    func children() -> [Node] {
        children(where: { _ in true })
    }

    func namedChildren() -> [Node] {
        children(where: \.isNamed)
    }

    func firstChild(withType type: String) -> Node? {
        (0..<childCount).lazy.compactMap { child(at: $0) }.first { $0.nodeType == type }
    }

    func allChildren(withType type: String) -> [Node] {
        children(where: { $0.nodeType == type })
    }

    func hasChild(withType type: String) -> Bool {
        (0..<childCount).contains { child(at: $0)?.nodeType == type }
    }

    /// `1 +` the count of decision-point nodes in this node's subtree, as ``BranchNodeTypes`` defines them.
    func cyclomaticComplexity(branchKinds: Set<String>, fallbackMarkers: [String: Set<String>] = [:]) -> Int {
        let branches = BranchNodeTypes(decisions: branchKinds, fallbackMarkers: fallbackMarkers)
        var collector = ComplexityCollector(branches: branches)
        collect(with: NodeRoleTable(NodeRoleTypes(branches: branches.decisions))) { collector.visit($0) }
        return collector.complexity
    }

    private func children(where isIncluded: (Node) -> Bool) -> [Node] {
        TreeWalkCounters.current?.childArrays.record()
        let cursor = treeCursor
        guard cursor.goToFirstChild() else { return [] }
        var children: [Node] = []
        repeat {
            if let child = cursor.currentNode, isIncluded(child) { children.append(child) }
        } while cursor.gotoNextSibling()
        return children
    }
}
