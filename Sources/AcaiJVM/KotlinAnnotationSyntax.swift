import AcaiCore
import AcaiTreeSitter

/// One annotation for `@get:JvmName("x")`, one per entry for `@[Inject Named("x")]`.
struct KotlinAnnotationSyntax {
    let context: SourceFileContext

    /// `nil` when `node` is no annotation.
    func annotations(_ node: Node) -> [Annotation]? {
        guard node.nodeType == "annotation" else { return nil }
        return node.namedChildren().compactMap(annotation(from:))
    }

    private func annotation(from node: Node) -> Annotation? {
        switch node.nodeType {
        case "user_type":
            return Annotation(name: simpleName(of: node))
        case "constructor_invocation":
            guard let type = node.firstChild(withType: "user_type") else { return nil }
            return Annotation(
                name: simpleName(of: type),
                arguments: node.firstChild(withType: "value_arguments")?.argumentListText(in: context))
        default:
            return nil
        }
    }

    private func simpleName(of userType: Node) -> String {
        (userType.allChildren(withType: "type_identifier").last ?? userType).text(in: context)
    }
}
