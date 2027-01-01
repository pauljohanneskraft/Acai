/// Feature-envy detection for a type: how many of its methods talk to *another* declared type more
/// than to the type they belong to (Fowler's "a method more interested in another class than its
/// own"). A high count marks logic living in the wrong place.
struct FeatureEnvy {
    let type: TypeDeclaration
    let index: ArtifactIndex
    let modules: ModuleMap

    /// Count of methods that interact with some single other declared type more than with their owner.
    var enviousMethodCount: Int {
        let ownProperties = Set(type.members.filter(\.isStoredProperty).map(\.name))
        return type.members.filter { $0.kind == .method && isEnvious($0, ownProperties: ownProperties) }.count
    }

    /// A method is envious when its heaviest interaction with a single foreign declared type outweighs
    /// its interaction with its own type (self-dispatched calls plus reads of its own stored
    /// properties). Methods that touch nothing foreign never qualify.
    private func isEnvious(_ method: Member, ownProperties: Set<String>) -> Bool {
        var foreign: [String: Int] = [:]
        var own = 0
        let site = index.site(in: type, filePath: method.location?.filePath, modules: modules)
        for call in method.callSites {
            switch classify(call.receiver, at: site) {
            case .own:
                own += 1
            case .foreign(let id):
                foreign[id, default: 0] += 1
            case .unknown:
                continue
            }
        }
        for read in method.fieldReads where read.receiver == nil && ownProperties.contains(read.name) {
            own += 1
        }
        for name in method.referencedTypeNames {
            if case .foreign(let id) = classifyTypeName(name, at: site) { foreign[id, default: 0] += 1 }
        }
        return (foreign.values.max() ?? 0) > own
    }

    /// Where an interaction is directed: the type itself, another declared type (by id), or an
    /// unresolved/external reference that doesn't count either way.
    private enum Target {
        case own
        case foreign(String)
        case unknown
    }

    private func classify(_ receiver: CallReceiver, at site: ReferenceSite) -> Target {
        switch receiver {
        case .selfDispatch:
            return .own
        case .type(let name):
            return classifyTypeName(name, at: site)
        case .free, .unknown, .unresolvedTypeName, .propertyChain, .ownProperty, .ownMethodReturn, .memberChain:
            return .unknown
        }
    }

    private func classifyTypeName(_ name: String, at site: ReferenceSite) -> Target {
        if name == type.name { return .own }
        guard let id = index.resolve(name, at: site).declaredID, id != type.id else { return .unknown }
        return .foreign(id)
    }
}
