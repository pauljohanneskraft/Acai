extension Member {
    /// One separately declared accessor of a property; a setter takes the incoming value as a parameter.
    var isAccessor: Bool { kind == .property && isComputed }

    /// The one property this accessor and `other` declare: the getter supplies identity, the setter a type.
    func folding(_ other: Member) -> Member {
        let getter = parameters.isEmpty ? self : other
        let setter = parameters.isEmpty ? other : self
        var merged = getter
        merged.type = getter.type ?? setter.parameters.first?.type
        merged.documentation = getter.documentation ?? setter.documentation
        merged.callSites = getter.callSites + setter.callSites
        merged.assignments = getter.assignments + setter.assignments
        merged.fieldReads = getter.fieldReads + setter.fieldReads
        merged.referencedTypeNames = getter.referencedTypeNames + setter.referencedTypeNames
        let complexities = [getter.cyclomaticComplexity, setter.cyclomaticComplexity].compactMap { $0 }
        merged.cyclomaticComplexity = complexities.isEmpty ? nil : complexities.reduce(0, +)
        if !setter.parameters.isEmpty, setter.accessLevel != getter.accessLevel {
            merged.setAccessLevel = setter.accessLevel
        }
        return merged
    }
}

extension Array where Element == Member {
    /// One property per accessor pair, at the getter's position; a getter with no setter is `readonly`.
    public var collapsingAccessorPairs: [Member] {
        var result: [Member] = []
        var positions: [String: Int] = [:]
        var settable: Set<String> = []

        for member in self {
            guard member.isAccessor else {
                result.append(member)
                continue
            }
            if !member.parameters.isEmpty { settable.insert(member.name) }
            if let position = positions[member.name] {
                result[position] = result[position].folding(member)
            } else {
                positions[member.name] = result.count
                result.append(member)
            }
        }

        for (name, position) in positions {
            // Still carrying parameters means no getter was found: the incoming value is the type.
            if !result[position].parameters.isEmpty {
                result[position].type = result[position].parameters.first?.type
            }
            result[position].parameters = []
            if settable.contains(name) {
                result[position].modifiers.removeAll { $0 == .readonly }
            } else if !result[position].modifiers.contains(.readonly) {
                result[position].modifiers.append(.readonly)
            }
        }
        return result
    }
}
