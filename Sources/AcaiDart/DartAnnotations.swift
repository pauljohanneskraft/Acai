import AcaiCore
import AcaiTreeSitter

struct DartAnnotations {
    let context: SourceFileContext

    func annotations(of node: Node) -> [Annotation] {
        node.children().compactMap { $0.nodeType == "annotation" ? annotation($0) : nil }
    }

    func annotation(_ node: Node) -> Annotation {
        let name = node.child(byFieldName: "name")
        let simpleName = name.flatMap { $0.child(byFieldName: "name") ?? $0 }
        return Annotation(
            name: simpleName?.text(in: context) ?? node.text(in: context),
            arguments: node.firstChild(withType: "arguments")?.argumentListText(in: context))
    }

    /// One declaration like `@override int a, b;` yields several members that share the annotations.
    func assign(_ annotations: [Annotation], toMembersFrom startIndex: Int, in members: inout [Member]) {
        guard !annotations.isEmpty, startIndex < members.count else { return }
        // `.override` exempts the member from the dead-code scan.
        let isOverride = annotations.contains { $0.matchKey == "override" }
        for index in startIndex..<members.count {
            members[index].annotations = annotations
            if isOverride, !members[index].modifiers.contains(.override) {
                members[index].modifiers.append(.override)
            }
        }
    }
}
