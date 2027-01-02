/// One declared member of a type: a property, method, initializer, deinitializer, or subscript
/// (see `kind`). Carries the signature the diagram layer renders (name/type/parameters/modifiers)
/// plus optional body-derived analysis (`callSites`, `assignments`, `referencedTypeNames`) used by
/// sequence/call-graph/state diagrams and the coupling metrics. Downstream treats absent body data
/// as "not analysed", never as "none present".
public struct Member: Codable, Equatable, Hashable, Sendable {
    public var name: String
    /// What kind of member this is — selects the diagram compartment (see `isProperty`/`isMethod`).
    public var kind: MemberKind
    /// The member's visibility. Always set: each parser resolves the language default when the
    /// source has no explicit modifier.
    public var accessLevel: AccessLevel
    /// The setter's access level, when narrower than the getter (e.g. `private(set)`). `nil` when
    /// the setter matches `accessLevel`.
    public var setAccessLevel: AccessLevel?
    /// Declaration modifiers (`static`, `final`, `override`, …) in source order.
    public var modifiers: [Modifier]
    /// The member's type: a property's value type, or a method/initializer's return type. `nil` when
    /// the source declares none; structural edges are only inferred when this is non-nil.
    public var type: TypeReference?
    /// The formal parameters, for methods/initializers/subscripts; empty for properties.
    public var parameters: [Parameter]
    public var genericParameters: [GenericParameter]
    public var isComputed: Bool
    public var annotations: [Annotation]
    /// Where the member is declared. Drives provenance-aware module attribution (a cross-module
    /// extension's members attribute to the extension's file).
    public var location: SourceLocation?
    /// Statically-observable calls made inside this member's body. Empty for members whose bodies
    /// aren't analysed (protocol requirements, abstract declarations) or the parser doesn't emit yet.
    public var callSites: [CallSite]
    /// Statically-observable writes inside this member's body, in source order. Populated for
    /// assignments whose target is a plain identifier or explicit `self`/`this` member access.
    public var assignments: [VariableAssignment]
    /// Statically-observable reads of properties inside this member's body: a bare identifier or
    /// explicit `self`/`this` access to a known property (`receiver == nil`), plus
    /// `Type.field` static reads. Best-effort; feeds ``LcomAnalysis``/`FeatureEnvy`.
    public var fieldReads: [FieldAccess] = []
    /// Own-member candidates the parser could not check, kept until extensions merge: see
    /// ``CodeArtifact/resolvingDeferredFieldReads()``.
    public var deferredFieldReads: [FieldAccess]?
    /// For stored properties: the declaration initializer's classified value, when captured.
    public var initialValue: VariableAssignment.Value?
    /// Bare type names referenced inside this member's body or initializer — constructions
    /// (`Foo()`), static/enum access (`Foo.bar`), casts/metatypes. Feeds the coupling metrics
    /// (``CodeArtifact/computeMetrics()``) for construction/body dependencies invisible in signatures.
    /// Not added to the relationship graph, so diagrams are unaffected.
    public var referencedTypeNames: [String] = []
    /// This method's cyclomatic complexity: `1 +` the number of decision points (branches, loops,
    /// `case`s, `catch`es, short-circuit `&&`/`||`, ternaries). `nil` when not computed, so an
    /// aggregate metric can tell "no branches" from "not measured".
    public var cyclomaticComplexity: Int?
    /// The declaration's documentation as prose, markers stripped. `nil` when it carries none.
    public var documentation: String?
    /// Called by its own name (`Db._internal()`); a bare construction never reaches it.
    public var isNamedConstructor: Bool { namedConstructor == true }
    /// `nil` rather than `false`, so that the JSON names only the members it is true of.
    private var namedConstructor: Bool? // swiftlint:disable:this discouraged_optional_boolean

    public init(
        name: String,
        kind: MemberKind,
        accessLevel: AccessLevel,
        setAccessLevel: AccessLevel? = nil,
        modifiers: [Modifier] = [],
        type: TypeReference? = nil,
        parameters: [Parameter] = [],
        genericParameters: [GenericParameter] = [],
        isComputed: Bool = false,
        annotations: [Annotation] = [],
        location: SourceLocation? = nil,
        callSites: [CallSite] = [],
        assignments: [VariableAssignment] = [],
        fieldReads: [FieldAccess] = [],
        deferredFieldReads: [FieldAccess]? = nil,
        initialValue: VariableAssignment.Value? = nil,
        referencedTypeNames: [String] = [],
        cyclomaticComplexity: Int? = nil,
        documentation: String? = nil,
        isNamedConstructor: Bool = false
    ) {
        self.name = name
        self.kind = kind
        self.accessLevel = accessLevel
        self.setAccessLevel = setAccessLevel
        self.modifiers = modifiers
        self.type = type
        self.parameters = parameters
        self.genericParameters = genericParameters
        self.isComputed = isComputed
        self.annotations = annotations
        self.location = location
        self.callSites = callSites
        self.assignments = assignments
        self.fieldReads = fieldReads
        self.deferredFieldReads = deferredFieldReads
        self.initialValue = initialValue
        self.referencedTypeNames = referencedTypeNames
        self.cyclomaticComplexity = cyclomaticComplexity
        self.documentation = documentation
        namedConstructor = isNamedConstructor ? true : nil
    }

    /// Whether this member belongs in the "attributes" compartment of a class diagram.
    public var isProperty: Bool { kind == .property || kind == .subscript }

    /// Whether this member belongs in the "operations" compartment of a class diagram.
    public var isMethod: Bool { kind == .method || kind == .initializer || kind == .deinitializer }

    /// A stored property (data): a property with a stored backing, not a computed getter. The cohesion
    /// and data-class metrics reason about *stored fields*, so a computed property never qualifies.
    public var isStoredProperty: Bool { kind == .property && !isComputed }

    /// Behaviour (code, not data): methods/inits/deinits, computed properties (their getter is code),
    /// and subscripts. The complement of ``isStoredProperty`` — the two partition all members.
    public var isBehaviour: Bool { isMethod || (kind == .property && isComputed) || kind == .subscript }

    public func isVisible(atLeast minimum: AccessLevel?) -> Bool {
        accessLevel.isVisible(atLeast: minimum)
    }

    /// Whether this is a publicly *settable* stored property: its setter (`setAccessLevel`, or
    /// `accessLevel` when the setter isn't narrowed) is public/open. Mirrors the `mutablePublicState`
    /// smell — publicly mutable state that breaks encapsulation.
    public var isPubliclySettable: Bool {
        kind == .property && !isComputed
            && (setAccessLevel ?? accessLevel).visibilityRank >= AccessLevel.public.visibilityRank
    }
}

extension Sequence where Element == Member {
    public func visible(atLeast minimum: AccessLevel?) -> [Member] {
        filter { $0.isVisible(atLeast: minimum) }
    }
}
