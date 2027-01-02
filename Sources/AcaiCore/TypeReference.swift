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
    /// The types a compound such as a tuple or composition is made of, all spelled in ``name`` already.
    public var componentTypes: [TypeReference]
    /// Whether the reference is optional/nullable (`Foo?`) — surfaces as `0..1` multiplicity.
    public var isOptional: Bool
    /// Whether the reference is an array/collection of ``name`` (`[Foo]`) — surfaces as `*` multiplicity.
    public var isArray: Bool
    /// Levels of indirection in a language that spells them (`Foo **` → `2`), `0` where there are none.
    public var pointerDepth: Int
    /// Per dimension, outermost first (`int[3][4]` → `[3, 4]`); `nil` where unsized or not a literal.
    public var arrayExtents: [Int?]

    public init(
        name: String,
        genericArguments: [TypeReference] = [],
        componentTypes: [TypeReference] = [],
        isOptional: Bool = false,
        isArray: Bool = false,
        pointerDepth: Int = 0,
        arrayExtents: [Int?] = []
    ) {
        self.name = name
        self.genericArguments = genericArguments
        self.componentTypes = componentTypes
        self.isOptional = isOptional
        self.isArray = isArray
        self.pointerDepth = pointerDepth
        self.arrayExtents = arrayExtents
    }

    private enum CodingKeys: String, CodingKey {
        case name, genericArguments, componentTypes, isOptional, isArray, pointerDepth, arrayExtents
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        genericArguments = try container.decode([TypeReference].self, forKey: .genericArguments)
        componentTypes = try container.decodeIfPresent([TypeReference].self, forKey: .componentTypes) ?? []
        isOptional = try container.decode(Bool.self, forKey: .isOptional)
        isArray = try container.decode(Bool.self, forKey: .isArray)
        pointerDepth = try container.decodeIfPresent(Int.self, forKey: .pointerDepth) ?? 0
        arrayExtents = try container.decodeIfPresent([Int?].self, forKey: .arrayExtents) ?? []
    }

    /// Components and indirection are written only when non-default, so most references never carry them.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(genericArguments, forKey: .genericArguments)
        if !componentTypes.isEmpty { try container.encode(componentTypes, forKey: .componentTypes) }
        try container.encode(isOptional, forKey: .isOptional)
        try container.encode(isArray, forKey: .isArray)
        if pointerDepth != 0 { try container.encode(pointerDepth, forKey: .pointerDepth) }
        if !arrayExtents.isEmpty { try container.encode(arrayExtents, forKey: .arrayExtents) }
    }
}
