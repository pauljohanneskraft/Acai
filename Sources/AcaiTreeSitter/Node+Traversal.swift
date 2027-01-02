public extension Node {

    /// Moves one cursor, so a tree nested thousands of levels deep cannot overflow the stack.
    func walkPreorder(_ visit: (Node) -> Void) {
        walk(descendingInto: { _ in true }, visit: visit)
    }

    func walkNamedPreorder(_ visit: (Node) -> Void) {
        walk(descendingInto: \.isNamed, visit: visit)
    }

    /// Searches the whole subtree's named nodes in pre-order, stopping at the first match.
    func firstDescendant(withType type: String) -> Node? {
        var stack: [Node] = namedChildren().reversed()
        while let node = stack.popLast() {
            if node.nodeType == type { return node }
            stack.append(contentsOf: node.namedChildren().reversed())
        }
        return nil
    }

    /// A descendant that `descendingInto` rejects is skipped with its subtree.
    private func walk(descendingInto isIncluded: (Node) -> Bool, visit: (Node) -> Void) {
        let visits = TreeWalkCounters.current?.nodeVisits
        let cursor = treeCursor
        var depth = 0
        while true {
            if let node = cursor.currentNode, depth == 0 || isIncluded(node) {
                visits?.record()
                visit(node)
                if cursor.goToFirstChild() {
                    depth += 1
                    continue
                }
            }
            while depth == 0 || !cursor.gotoNextSibling() {
                guard depth > 0, cursor.gotoParent() else { return }
                depth -= 1
            }
        }
    }
}
