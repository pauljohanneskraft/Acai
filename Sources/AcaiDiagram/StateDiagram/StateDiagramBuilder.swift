import AcaiCore

/// Builds a value-flow `StateDiagram` for the variable selected in `configuration`, from a
/// `CodeArtifact`.
///
/// States are the distinct enumerable values (enum cases, literals, nil) that the variable is
/// assigned anywhere in the artifact, plus its declared initial value. Within one member body,
/// consecutive assignments form a transition chain labeled with that member; each member's first
/// assignment is also reachable from the initial pseudo-state.
///
/// A value you instantiate with the configuration and ask to `build(from:)`. Build from a
/// `resolvingExtensions()`-ed artifact so members declared in extensions are visible.
///
/// Known limitations (documented behaviour, not bugs):
/// - Branch-insensitive: assignments in different `if`/`switch` arms of the same body appear as one
///   sequential chain.
/// - No scope tracking: a local variable shadowing the property is counted.
public struct StateDiagramBuilder: Sendable {
    public var configuration: StateDiagramConfiguration

    public init(configuration: StateDiagramConfiguration) {
        self.configuration = configuration
    }

    public func build(from artifact: CodeArtifact) throws -> StateDiagram {
        try StateAnalysis(artifact: artifact, configuration: configuration).buildDiagram()
    }
}

private struct StateAnalysis {
    let configuration: StateDiagramConfiguration
    /// The variable's declaring member (for its initial value).
    let variable: Member
    /// Members whose bodies assign the variable, with the relevant assignments,
    /// in declaration order.
    let mutatingMembers: [(memberName: String, assignments: [VariableAssignment])]

    init(artifact: CodeArtifact, configuration: StateDiagramConfiguration) throws {
        self.configuration = configuration
        if let typeName = configuration.typeName {
            guard let type = artifact.types.firstInTree(named: typeName),
                  let property = type.members.first(where: {
                      $0.kind == .property && !$0.isComputed && $0.name == configuration.variableName
                  })
            else {
                throw StateDiagramAnalysisError.variableNotFound(
                    typeName: typeName, variableName: configuration.variableName
                )
            }
            variable = property
            mutatingMembers = configuration.members(
                assigningPropertyOf: type, freeFunctions: artifact.freestandingFunctions
            )
        } else {
            guard let global = artifact.globalVariables.first(where: { $0.name == configuration.variableName })
            else {
                throw StateDiagramAnalysisError.variableNotFound(
                    typeName: nil, variableName: configuration.variableName
                )
            }
            variable = global
            mutatingMembers = configuration.members(assigningGlobalIn: artifact)
        }
    }

    // MARK: - Diagram Assembly

    func buildDiagram() throws -> StateDiagram {
        try validateBounded()

        let initialKey = (variable.initialValue?.kind).flatMap { kind in
            kind == .expression ? nil : variable.initialValue?.text
        }

        var stateKeys: [String] = []
        func register(_ key: String) {
            if !stateKeys.contains(key) { stateKeys.append(key) }
        }
        if let initialKey { register(initialKey) }
        for (_, assignments) in mutatingMembers {
            for assignment in assignments { register(assignment.value.text) }
        }

        guard !stateKeys.isEmpty else {
            throw StateDiagramAnalysisError.noAssignments(variableName: configuration.variableName)
        }
        guard stateKeys.count <= configuration.maxStates else {
            throw StateDiagramAnalysisError.tooManyStates(
                count: stateKeys.count, limit: configuration.maxStates
            )
        }

        let initialId = "__initial"
        var states = [StateDiagram.State(id: initialId, name: "", kind: .initial)]
        states += stateKeys.map(StateDiagram.State.init(value:))

        var transitions: [StateDiagram.Transition] = []
        var seen = Set<String>()
        func addTransition(from: String, to: String, event: String?) {
            let key = "\(from)→\(to)→\(event ?? "")"
            guard seen.insert(key).inserted else { return }
            transitions.append(StateDiagram.Transition(from: from, to: to, event: event))
        }

        if let initialKey {
            addTransition(from: initialId, to: StateDiagram.State(value: initialKey).id, event: nil)
        }
        for (memberName, assignments) in mutatingMembers {
            let event = "\(memberName)()"
            let ids = assignments.map { StateDiagram.State(value: $0.value.text).id }
            guard let first = ids.first else { continue }
            addTransition(from: initialId, to: first, event: event)
            for (from, to) in zip(ids, ids.dropFirst()) {
                addTransition(from: from, to: to, event: event)
            }
        }

        return StateDiagram(title: title, states: states, transitions: transitions)
    }

    /// Throws when any assignment makes the state space non-enumerable. The
    /// declared initial value is exempt: a runtime initializer (e.g. `Date()`)
    /// is ignored rather than poisoning an otherwise enumerable variable.
    private func validateBounded() throws {
        for (memberName, assignments) in mutatingMembers {
            for assignment in assignments {
                if assignment.op == .compound {
                    throw StateDiagramAnalysisError.unboundedAssignment(
                        memberName: memberName,
                        reason: "the compound mutation '\(assignment.value.text)' "
                            + "of '\(assignment.targetName)' depends on the previous value",
                        location: assignment.location
                    )
                }
                if assignment.value.kind == .expression {
                    throw StateDiagramAnalysisError.unboundedAssignment(
                        memberName: memberName,
                        reason: "'\(assignment.targetName)' is assigned the "
                            + "non-enumerable expression '\(assignment.value.text)'",
                        location: assignment.location
                    )
                }
            }
        }
    }

    private var title: String {
        if let typeName = configuration.typeName {
            return "\(typeName).\(configuration.variableName)"
        }
        return "\(configuration.variableName) (global)"
    }
}

private extension StateDiagram.State {
    init(value: String) {
        let safe = value.map { ($0.isLetter || $0.isNumber) ? String($0) : "_" }.joined()
        self.init(id: "state_\(safe)", name: value, kind: .normal)
    }
}

private extension [TypeDeclaration] {
    func firstInTree(named name: String) -> TypeDeclaration? {
        for type in self {
            if type.name == name || type.qualifiedName == name || type.unqualifiedID == name { return type }
            if let nested = type.nestedTypes.firstInTree(named: name) { return nested }
        }
        return nil
    }
}

private extension StateDiagramConfiguration {
    typealias AssigningMember = (memberName: String, assignments: [VariableAssignment])

    /// Includes free functions that write through a receiver of the type, as C's `d->state = …` does.
    func members(assigningPropertyOf type: TypeDeclaration, freeFunctions: [Member]) -> [AssigningMember] {
        var result: [AssigningMember] = type.members.compactMap { member in
            let relevant = member.assignments.filter {
                $0.targetName == variableName
                    && ($0.targetReceiver == nil || $0.targetReceiver == type.name)
            }
            return relevant.isEmpty ? nil : (member.name, relevant)
        }
        for function in freeFunctions {
            let relevant = function.assignments.filter {
                $0.targetName == variableName && $0.targetReceiver == type.name
            }
            if !relevant.isEmpty { result.append((function.name, relevant)) }
        }
        return result
    }

    /// Skips types that declare a property of the same name: their writes target that property.
    func members(assigningGlobalIn artifact: CodeArtifact) -> [AssigningMember] {
        var result: [AssigningMember] = []
        func relevant(_ member: Member) -> [VariableAssignment] {
            member.assignments.filter {
                $0.targetName == variableName && $0.targetReceiver == nil
            }
        }
        for function in artifact.freestandingFunctions {
            let assignments = relevant(function)
            if !assignments.isEmpty { result.append((function.name, assignments)) }
        }
        func walk(_ types: [TypeDeclaration]) {
            for type in types {
                let shadowed = type.members.contains {
                    $0.kind == .property && $0.name == variableName
                }
                if !shadowed {
                    for member in type.members {
                        let assignments = relevant(member)
                        if !assignments.isEmpty {
                            result.append(("\(type.name).\(member.name)", assignments))
                        }
                    }
                }
                walk(type.nestedTypes)
            }
        }
        walk(artifact.types)
        return result
    }
}
