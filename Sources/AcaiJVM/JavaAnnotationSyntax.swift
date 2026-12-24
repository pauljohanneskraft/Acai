import AcaiCore
import AcaiTreeSitter

struct JavaAnnotationSyntax {
    let context: SourceFileContext

    /// `nil` when `node` is no annotation.
    func annotation(_ node: Node) -> Annotation? {
        guard node.nodeType == "annotation" || node.nodeType == "marker_annotation",
              let name = node.child(byFieldName: "name") else { return nil }
        let simpleName = name.child(byFieldName: "name") ?? name
        return Annotation(
            name: simpleName.text(in: context),
            arguments: node.child(byFieldName: "arguments")?.argumentListText(in: context))
    }
}
