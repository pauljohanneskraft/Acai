public struct ReferenceOwnership: Sendable, Equatable, Hashable, Codable {
    public static let byValue = ReferenceOwnership(kind: .composition, multiplicity: "1")
    public static let many = ReferenceOwnership(kind: .aggregation, multiplicity: "*")
    public static let optional = ReferenceOwnership(kind: .composition, multiplicity: "0..1")

    public var kind: Relationship.Kind
    public var multiplicity: String

    public init(kind: Relationship.Kind, multiplicity: String) {
        self.kind = kind
        self.multiplicity = multiplicity
    }

    /// What is held through this and then through `inner`: the weaker kind and the wider multiplicity.
    public func holding(_ inner: ReferenceOwnership) -> ReferenceOwnership {
        let multiplicities = [multiplicity, inner.multiplicity]
        let widest = [Self.many.multiplicity, Self.optional.multiplicity].first(where: multiplicities.contains)
        return ReferenceOwnership(
            kind: kind == .composition ? inner.kind : kind,
            multiplicity: widest ?? (multiplicity == Self.byValue.multiplicity ? inner.multiplicity : multiplicity))
    }
}
