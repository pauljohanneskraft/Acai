import AcaiCore

/// `accessLevel` is non-optional: each language extractor resolves its own default when the source
/// has no explicit modifier (Java → `packagePrivate`, Kotlin → `public`), so the engine never sees a
/// type or member without a visibility.
public struct ModifierInfo: Equatable, Sendable {
    public var accessLevel: AccessLevel
    public var modifiers: [Modifier]
    public var annotations: [Annotation]

    public init(
        accessLevel: AccessLevel,
        modifiers: [Modifier] = [],
        annotations: [Annotation] = []
    ) {
        self.accessLevel = accessLevel
        self.modifiers = modifiers
        self.annotations = annotations
    }
}
