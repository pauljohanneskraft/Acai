/// A directed edge between two types in the diagram graph (inheritance, composition, a dependency,
/// …). Produced by parsers and resolved/deduplicated during enrichment; consumed by the diagram and
/// metrics layers.
public struct Relationship: Codable, Equatable, Hashable, Sendable {
    public var kind: Kind
    /// Identity of the edge's tail type. Parsers may emit a name; enrichment resolves it to a type
    /// `id` via the name→id index. An endpoint that resolves to no known type stays as the bare name
    /// and renders as an external node.
    public var source: String
    public var target: String
    /// Optional multiplicity/role label shown at the `source`/`target` end (e.g. `1`, `0..*`).
    public var sourceLabel: String?
    public var targetLabel: String?
    /// Optional label shown along the edge (e.g. the member name behind an association).
    public var label: String?
    /// File path of the declaration that *produced* this edge (e.g. the member or extension that
    /// references `target`), when known. Provenance only: an edge inferred from an extension on a
    /// foreign type originates in the extension's file, not the source type's home file — which is
    /// what makes module attribution correct for cross-module extensions. It is deliberately
    /// **excluded from identity** (`==`/`hash`): two edges between the same pair are "the same edge"
    /// regardless of which file declared them, so dedup, diffing and set membership ignore it.
    public var origin: String?
    /// Line in ``origin`` of the declaration that produced this edge. Provenance only, like ``origin``.
    public var originLine: Int?
    /// The other declarations behind this edge or a weaker one it covers. Provenance only, like ``origin``.
    public var furtherOrigins: [Origin]?

    public struct Origin: Codable, Equatable, Hashable, Sendable {
        public var filePath: String
        public var line: Int?

        public init(filePath: String, line: Int? = nil) {
            self.filePath = filePath
            self.line = line
        }
    }

    public init(
        kind: Kind,
        source: String,
        target: String,
        sourceLabel: String? = nil,
        targetLabel: String? = nil,
        label: String? = nil,
        origin: String? = nil,
        originLine: Int? = nil,
        furtherOrigins: [Origin]? = nil
    ) {
        self.kind = kind
        self.source = source
        self.target = target
        self.sourceLabel = sourceLabel
        self.targetLabel = targetLabel
        self.label = label
        self.origin = origin
        self.originLine = originLine
        self.furtherOrigins = furtherOrigins
    }

    /// Every known declaration that produces this edge, ``origin`` first.
    public var origins: [Origin] {
        [primaryOrigin].compactMap { $0 } + (furtherOrigins ?? [])
    }

    private var primaryOrigin: Origin? {
        origin.map { Origin(filePath: $0, line: originLine) }
    }

    func addingOrigins(_ origins: [Origin]) -> Relationship {
        var copy = self
        let further = ((furtherOrigins ?? []) + origins).uniqued().filter { $0 != primaryOrigin }
        copy.furtherOrigins = further.isEmpty ? nil : further
        return copy
    }

    /// Identity ignores the origins (provenance metadata, not part of what the edge *is*).
    public static func == (lhs: Relationship, rhs: Relationship) -> Bool {
        lhs.kind == rhs.kind && lhs.source == rhs.source && lhs.target == rhs.target
            && lhs.sourceLabel == rhs.sourceLabel && lhs.targetLabel == rhs.targetLabel
            && lhs.label == rhs.label
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(source)
        hasher.combine(target)
        hasher.combine(sourceLabel)
        hasher.combine(targetLabel)
        hasher.combine(label)
    }

    /// Redundant-edge collapsing keeps the strongest kind between a pair, in roughly this order:
    /// inheritance/conformance/extension > composition/aggregation > association > dependency.
    public enum Kind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
        /// Class/`extends` inheritance (solid line, hollow triangle).
        case inheritance
        /// Protocol/interface conformance or `implements` (dashed line, hollow triangle).
        case conformance
        /// Strong "owns" containment — a stored property of a non-shared value type (filled diamond).
        case composition
        /// Weak "has-a" reference — a stored property of a reference/shared type (hollow diamond).
        case aggregation
        /// A named link weaker than aggregation (plain line).
        case association
        /// A use/construction/parameter dependency, not a stored relationship (dashed arrow).
        case dependency
        /// An `extension`/category augmenting an existing type.
        case `extension`
        /// A type nested inside another (`Outer.Inner`).
        case nesting
    }
}
