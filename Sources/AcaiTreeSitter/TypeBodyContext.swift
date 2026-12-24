import AcaiCore

/// What one walk of a type's body accumulates.
public struct TypeBodyContext: Sendable {

    public var members: [Member]

    public var nestedTypes: [TypeDeclaration]

    public var enumCases: [EnumCase]

    public init(
        members: [Member] = [],
        nestedTypes: [TypeDeclaration] = [],
        enumCases: [EnumCase] = []
    ) {
        self.members = members
        self.nestedTypes = nestedTypes
        self.enumCases = enumCases
    }

    public func callSiteScope(knownTypeNames: Set<String>) -> CallSiteScope {
        CallSiteScope(members: MemberIndex(members: members), knownTypeNames: knownTypeNames)
    }

    // MARK: - Documentation

    public struct Mark: Sendable {
        fileprivate let members: Int
        fileprivate let nestedTypes: Int
        fileprivate let enumCases: Int
    }

    public var mark: Mark {
        Mark(members: members.count, nestedTypes: nestedTypes.count, enumCases: enumCases.count)
    }

    /// Gives `prose` to every declaration added since `mark` that has no documentation of its own.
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
