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
            guard child.nodeType == "export_clause" else { return exportedValues(of: child) }
            return child.namedChildren().compactMap { $0.child(byFieldName: "name")?.text(in: context) }
        }
    }

    private func commonJSExports(of expression: Node) -> [String] {
        if expression.nodeType == "sequence_expression" { return expression.namedChildren().flatMap(commonJSExports) }
        guard expression.nodeType == "assignment_expression",
              let left = expression.child(byFieldName: "left")?.text(in: context),
              let right = expression.child(byFieldName: "right") else { return [] }
        let inner = commonJSExports(of: right)
        return isExport(left) ? inner + exportedValues(of: assignedValue(of: right)) : inner
    }

    private func isExport(_ target: String) -> Bool {
        target == "module.exports"
            || ["module.exports.", "module.exports[", "exports.", "exports["].contains { target.hasPrefix($0) }
    }

    /// `c` in `a = b = c`.
    private func assignedValue(of node: Node) -> Node {
        guard node.nodeType == "assignment_expression", let right = node.child(byFieldName: "right")
        else { return node }
        return assignedValue(of: right)
    }

    /// Includes what a wrapper is called with, as in `observer(A)`.
    private func exportedValues(of node: Node) -> [String] {
        switch node.nodeType {
        case "identifier", "shorthand_property_identifier":
            return [node.text(in: context)]
        case "object":
            return node.namedChildren().flatMap { exportedValues(of: $0.child(byFieldName: "value") ?? $0) }
        case "call_expression":
            return node.child(byFieldName: "arguments")?.namedChildren().flatMap(exportedValues) ?? []
        case "parenthesized_expression", "non_null_expression", "as_expression", "satisfies_expression",
             "type_assertion":
            return node.namedChildren().flatMap(exportedValues)
        default:
            return []
        }
    }
}
