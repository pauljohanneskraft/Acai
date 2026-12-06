import AcaiCore

/// What one walk of a type's body accumulates, and the two things every Tree-sitter plugin wants
/// from it: a ``CallSiteScope`` over the members found so far, and the documentation above a body
/// child attached to whatever that child produced.
///
/// The body-level counterpart of
/// [DeclarationBuilder](/documentation/acaicore/declarationbuilder)'s file-level marking, in
/// `AcaiTreeSitter` because it vends a ``CallSiteScope``.
public struct TypeBodyContext: Sendable {

    public var members: [Member]

    public var nestedTypes: [TypeDeclaration]

    public var enumCases: [EnumCase]

    /// - Parameters:
    ///   - members: Declarations the type already carries before its body is walked — a Kotlin
    ///     primary constructor's properties, a Java record's components.
    public init(
        members: [Member] = [],
        nestedTypes: [TypeDeclaration] = [],
        enumCases: [EnumCase] = []
    ) {
        self.members = members
        self.nestedTypes = nestedTypes
        self.enumCases = enumCases
    }

    /// Everything the members found so far say about the names a body walker meets, including the
    /// untyped property names field-read capture filters on.
    ///
    /// Only complete once the walk is: a plugin whose scope must also see members declared further
    /// down the body builds that part from the tree instead.
    public func callSiteScope(knownTypeNames: Set<String>) -> CallSiteScope {
        CallSiteScope(members: MemberIndex(members: members), knownTypeNames: knownTypeNames)
    }

    // MARK: - Documentation

    /// A point in the accumulated declarations, so a caller that has just walked one body child can
    /// find what that walk added.
    public struct Mark: Sendable {
        fileprivate let members: Int
        fileprivate let nestedTypes: Int
        fileprivate let enumCases: Int
    }

    public var mark: Mark {
        Mark(members: members.count, nestedTypes: nestedTypes.count, enumCases: enumCases.count)
    }

    /// Documents every declaration added since `mark` — one body child can yield a member, several
    /// (a field declaration can list more than one name), a nested type or an enum case, and the
    /// prose above it documents whichever it was.
    ///
    /// A declaration that already carries documentation keeps it, as the more specific answer.
    /// `prose` is only read when the walk added something.
    public mutating func attachDocumentation(since mark: Mark, _ prose: () -> String?) {
        guard mark.members < members.count || mark.nestedTypes < nestedTypes.count
            || mark.enumCases < enumCases.count, let prose = prose() else { return }
        for index in mark.members..<members.count where members[index].documentation == nil {
            members[index].documentation = prose
        }
        for index in mark.nestedTypes..<nestedTypes.count where nestedTypes[index].documentation == nil {
            nestedTypes[index].documentation = prose
        }
        for index in mark.enumCases..<enumCases.count where enumCases[index].documentation == nil {
            enumCases[index].documentation = prose
        }
    }
}
