import AcaiCore

// MARK: - ModifierClassifier

public struct ModifierClassifier: Sendable {
    public enum Classification {
        case accessLevel(AccessLevel)
        case modifier(Modifier)
    }

    private let defaultAccessLevel: AccessLevel
    private let annotations: @Sendable (_ node: Node, _ context: SourceFileContext) -> [Annotation]?
    private let classify: @Sendable (_ nodeType: String, _ text: String) -> Classification?
    private let postProcess: @Sendable (inout ModifierInfo) -> Void

    /// `annotations` returns `nil` for a child that is no annotation, which then goes to `classify`.
    public init(
        defaultAccessLevel: AccessLevel,
        annotations: @escaping @Sendable (_ node: Node, _ context: SourceFileContext) -> [Annotation]?,
        classify: @escaping @Sendable (_ nodeType: String, _ text: String) -> Classification?,
        postProcess: @escaping @Sendable (inout ModifierInfo) -> Void = { _ in }
    ) {
        self.defaultAccessLevel = defaultAccessLevel
        self.annotations = annotations
        self.classify = classify
        self.postProcess = postProcess
    }

    /// `node` is the `modifiers` node itself, `nil` when the declaration has none.
    public func modifierInfo(for node: Node?, in context: SourceFileContext) -> ModifierInfo {
        guard let node else { return ModifierInfo(accessLevel: defaultAccessLevel) }

        var accessLevel: AccessLevel?
        var modifiers: [Modifier] = []
        var annotations: [Annotation] = []

        for child in node.children() {
            guard let nodeType = child.nodeType else { continue }
            if let childAnnotations = self.annotations(child, context) {
                annotations.append(contentsOf: childAnnotations)
                continue
            }

            switch classify(nodeType, child.text(in: context)) {
            case .accessLevel(let level):
                accessLevel = level
            case .modifier(let modifier):
                modifiers.append(modifier)
            case nil:
                break
            }
        }

        var info = ModifierInfo(
            accessLevel: accessLevel ?? defaultAccessLevel, modifiers: modifiers, annotations: annotations
        )
        postProcess(&info)
        return info
    }
}
