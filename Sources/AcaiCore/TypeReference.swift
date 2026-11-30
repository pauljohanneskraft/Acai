/// A reference to a type at a *use* site: a member's value/return type, a supertype, or a generic
/// argument. Identity is the bare ``name`` — the engine has no resolved pointer here, only a string.
///
/// **Producer contract:** ``name`` must be the **simple** type name (`List`, not
/// `kotlin.collections.List`). Primitive/collection classification (which drives composition-vs-
/// aggregation edges and multiplicity) does *exact* name matching, so a qualified name here silently
/// produces wrong edges. See ``CodeArtifact`` enrichment.
public struct TypeReference: Codable, Equatable, Hashable, Sendable {
    /// The referenced type's **simple** (unqualified) name. Used verbatim for primitive/collection
    /// classification and for resolving the reference to a declared type.
    public var name: String
    /// Recursive (`Dictionary<String, Foo>` → `[String, Foo]`). Only the top-level ``name`` is
    /// classified; arguments carry their own references.
    public var genericArguments: [TypeReference]
    /// Whether the reference is optional/nullable (`Foo?`) — surfaces as `0..1` multiplicity.
    public var isOptional: Bool
    /// Whether the reference is an array/collection of ``name`` (`[Foo]`) — surfaces as `*` multiplicity.
    public var isArray: Bool
    /// Levels of indirection in a language that spells them (`Foo **` → `2`), `0` where there are none.
    public var pointerDepth: Int
    /// A fixed array's declared element count (`char[4]` → `4`), `nil` when unsized or not literal.
    public var arrayExtent: Int?

    public init(
        name: String,
        genericArguments: [TypeReference] = [],
        isOptional: Bool = false,
        isArray: Bool = false,
        pointerDepth: Int = 0,
        arrayExtent: Int? = nil
    ) {
        self.name = name
        self.genericArguments = genericArguments
        self.isOptional = isOptional
        self.isArray = isArray
        self.pointerDepth = pointerDepth
        self.arrayExtent = arrayExtent
    }

    private enum CodingKeys: String, CodingKey {
        case name, genericArguments, isOptional, isArray, pointerDepth, arrayExtent
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        genericArguments = try container.decode([TypeReference].self, forKey: .genericArguments)
        isOptional = try container.decode(Bool.self, forKey: .isOptional)
        isArray = try container.decode(Bool.self, forKey: .isArray)
        pointerDepth = try container.decodeIfPresent(Int.self, forKey: .pointerDepth) ?? 0
        arrayExtent = try container.decodeIfPresent(Int.self, forKey: .arrayExtent)
    }

    /// Indirection is written only when non-default, so a language without pointers encodes as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(genericArguments, forKey: .genericArguments)
        try container.encode(isOptional, forKey: .isOptional)
        try container.encode(isArray, forKey: .isArray)
        if pointerDepth != 0 { try container.encode(pointerDepth, forKey: .pointerDepth) }
        try container.encodeIfPresent(arrayExtent, forKey: .arrayExtent)
    }
}
