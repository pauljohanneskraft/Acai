/// How a structural reference is held: the edge kind drawn for it and the multiplicity at its target.
///
/// A language supplies these through its ``LanguageConfiguration``, so the agnostic engine can draw a
/// uniquely-owning handle as a composition and a shared one as an aggregation without naming either.
public struct ReferenceOwnership: Sendable, Equatable, Hashable, Codable {
    public var kind: Relationship.Kind
    public var multiplicity: String

    public init(kind: Relationship.Kind, multiplicity: String) {
        self.kind = kind
        self.multiplicity = multiplicity
    }
}
