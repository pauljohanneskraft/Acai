import AcaiCore
import AcaiTreeSitter

/// Reads Dart `annotation` nodes (`@override`, `@Deprecated('msg')`) and applies them to the
/// members they precede. Stateless beyond `context`.
struct DartAnnotations {
    let context: SourceFileContext

    /// The annotations among a node's direct children.
    func annotations(of node: Node) -> [Annotation] {
        node.children().compactMap { $0.nodeType == "annotation" ? annotation($0) : nil }
    }

    func annotation(_ node: Node) -> Annotation {
        Annotation(source: node.text(in: context))
    }

    /// Applies the collected annotations to every member added since `startIndex` (a single
    /// declaration like `@override int a, b;` yields multiple fields that share the annotation).
    func assign(_ annotations: [Annotation], toMembersFrom startIndex: Int, in members: inout [Member]) {
        guard !annotations.isEmpty, startIndex < members.count else { return }
        // `@override` maps to the `.override` modifier, so the dead-code scan exempts it.
        let isOverride = annotations.contains { $0.matchKey == "override" }
        for index in startIndex..<members.count {
            members[index].annotations = annotations
            if isOverride, !members[index].modifiers.contains(.override) {
                members[index].modifiers.append(.override)
            }
        }
    }
}
