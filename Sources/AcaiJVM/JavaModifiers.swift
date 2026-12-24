import AcaiCore
import AcaiTreeSitter

// MARK: - JavaModifiers

struct JavaModifiers {
    let context: SourceFileContext

    private static let accessLevelMap: [String: AccessLevel] = [
        "public": .public, "private": .private, "protected": .protected
    ]
    private static let modifierMap: [String: Modifier] = [
        "static": .static, "final": .final, "abstract": .abstract,
        "synchronized": .synchronized, "volatile": .volatile,
        "transient": .transient, "native": .native,
        "strictfp": .strictfp, "default": .default
    ]

    // `@Override` becomes `.override`, which exempts the member from the dead-code scan.
    private static let classifier = ModifierClassifier(
        defaultAccessLevel: .packagePrivate,
        annotations: { node, context in JavaAnnotationSyntax(context: context).annotation(node).map { [$0] } },
        classify: { nodeType, _ in
            if let access = accessLevelMap[nodeType] { return .accessLevel(access) }
            if let modifier = modifierMap[nodeType] { return .modifier(modifier) }
            return nil
        },
        postProcess: { info in
            let hasOverrideAnnotation = info.annotations.contains { $0.matchKey == "override" }
            if !info.modifiers.contains(.override), hasOverrideAnnotation {
                info.modifiers.append(.override)
            }
        }
    )

    func info(for node: Node) -> ModifierInfo {
        Self.classifier.modifierInfo(for: node, in: context)
    }

    /// Reads the declaration's own `modifiers` child, if any.
    func info(fromParentOf node: Node) -> ModifierInfo {
        if let modifiersNode = node.firstChild(withType: "modifiers") {
            return info(for: modifiersNode)
        }
        return ModifierInfo(accessLevel: .packagePrivate, modifiers: [], annotations: [])
    }
}
