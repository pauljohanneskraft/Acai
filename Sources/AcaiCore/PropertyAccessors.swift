public enum AccessorRole: Sendable {
    case getter
    case setter
    case deleter
}

/// Which members of one type body are separately declared property accessors, by their position.
public struct PropertyAccessors: Sendable {
    private var roles: [Int: AccessorRole] = [:]

    public init() {}

    public mutating func record(_ role: AccessorRole, at index: Int) {
        roles[index] = role
    }

    public func folding(_ members: [Member]) -> [Member] {
        var result: [Member] = []
        var groups: [AccessorGroup.Key: AccessorGroup] = [:]
        for (index, member) in members.enumerated() {
            guard let role = roles[index] else {
                result.append(member)
                continue
            }
            let key = AccessorGroup.Key(member)
            if groups[key] == nil {
                groups[key] = AccessorGroup(position: result.count)
                result.append(member)
            }
            groups[key]?.add(member, as: role)
        }
        for group in groups.values {
            result[group.position] = group.property
        }
        return result
    }
}

private struct AccessorGroup {
    struct Key: Hashable {
        let name: String
        let isStatic: Bool

        init(_ member: Member) {
            name = member.name
            isStatic = member.modifiers.contains(.static) || member.modifiers.contains(.class)
        }
    }

    let position: Int
    private var getter: Member?
    private var setter: Member?
    private var others: [Member] = []

    init(position: Int) {
        self.position = position
    }

    mutating func add(_ member: Member, as role: AccessorRole) {
        switch role {
        case .getter where getter == nil:
            getter = member
        case .setter where setter == nil:
            setter = member
        default:
            others.append(member)
        }
    }

    var property: Member {
        let ordered = [getter, setter].compactMap { $0 } + others
        var merged = ordered[0]
        merged.parameters = []
        merged.type = getter?.type ?? setter?.parameters.last?.type
        merged.documentation = ordered.lazy.compactMap(\.documentation).first
        merged.modifiers = ordered.flatMap(\.modifiers).uniqued().filter { $0 != .readonly }
        if setter == nil { merged.modifiers.append(.readonly) }
        merged.annotations = ordered.flatMap(\.annotations).uniqued()
        merged.callSites = ordered.flatMap(\.callSites)
        merged.assignments = ordered.flatMap(\.assignments)
        merged.fieldReads = ordered.flatMap(\.fieldReads)
        merged.referencedTypeNames = ordered.flatMap(\.referencedTypeNames).uniqued()
        let complexities = ordered.compactMap(\.cyclomaticComplexity)
        merged.cyclomaticComplexity = complexities.isEmpty ? nil : complexities.reduce(1) { $0 + $1 - 1 }
        if let setter, setter.accessLevel != merged.accessLevel {
            merged.setAccessLevel = setter.accessLevel
        }
        return merged
    }
}
