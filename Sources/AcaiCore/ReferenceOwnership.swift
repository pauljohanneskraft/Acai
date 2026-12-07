/// How a structural reference is held, as a language's ``LanguageConfiguration`` describes it.
public struct ReferenceOwnership: Sendable, Equatable, Hashable, Codable {
    public var kind: Relationship.Kind
    public var multiplicity: String

    public init(kind: Relationship.Kind, multiplicity: String) {
        self.kind = kind
        self.multiplicity = multiplicity
    }
}
