import AcaiTreeSitter

/// The declarations a file exports apart from declaring them, as in `export { A }` or `module.exports = A`.
struct JSExportList {
    let context: SourceFileContext

    func localNames(in root: Node) -> Set<String> {
        Set(root.namedChildren().flatMap { statement -> [String] in
            switch statement.nodeType {
            case "export_statement":
                return moduleExports(of: statement)
            case "expression_statement":
                return statement.namedChildren().flatMap(commonJSExports)
            default:
                return []
            }
        })
    }

    private func moduleExports(of statement: Node) -> [String] {
        // `export { A } from "b"` names nothing declared here.
        guard statement.child(byFieldName: "source") == nil else { return [] }
        return statement.namedChildren().flatMap { child -> [String] in
            guard child.nodeType == "export_clause" else { return identifiers(in: child) }
            return child.namedChildren().compactMap { $0.child(byFieldName: "name")?.text(in: context) }
        }
    }

    private func commonJSExports(of expression: Node) -> [String] {
        guard expression.nodeType == "assignment_expression",
              let left = expression.child(byFieldName: "left")?.text(in: context),
              let right = expression.child(byFieldName: "right") else { return [] }
        let value = assignedValue(of: right)
        let inner = commonJSExports(of: right)
        if left == "module.exports" { return inner + exportedValues(of: value) }
        return inner + (left.hasPrefix("module.exports.") || left.hasPrefix("exports.") ? identifiers(in: value) : [])
    }

    /// `c` in `a = b = c`.
    private func assignedValue(of node: Node) -> Node {
        guard node.nodeType == "assignment_expression", let right = node.child(byFieldName: "right")
        else { return node }
        return assignedValue(of: right)
    }

    private func exportedValues(of node: Node) -> [String] {
        guard node.nodeType == "object" else { return identifiers(in: node) }
        return node.namedChildren().flatMap { identifiers(in: $0.child(byFieldName: "value") ?? $0) }
    }

    private func identifiers(in node: Node) -> [String] {
        ["identifier", "shorthand_property_identifier"].contains(node.nodeType) ? [node.text(in: context)] : []
    }
}
