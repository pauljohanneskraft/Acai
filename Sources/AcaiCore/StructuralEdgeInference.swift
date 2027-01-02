/// Infers a type's structural relationship edges from its declared members. Instantiate with the
/// language's type-name classification and an id resolver, then ask for a type's ``edges(for:)``:
///
/// - properties/subscripts → the ownership the language's configuration gives the reference,
/// - method/initializer parameter & return types → one dependency per referenced type, with every member's origin,
/// - a `typealias` target → dependency on its underlying type.
struct StructuralEdgeInference {
    /// Classifies primitive/collection type names (injected, language-supplied).
    let configuration: LanguageConfiguration
    /// Resolves a name written at a location.
    let resolveId: (String, SourceLocation?) -> String

    init(configuration: LanguageConfiguration, resolveId: @escaping (String, SourceLocation?) -> String) {
        self.configuration = configuration
        self.resolveId = resolveId
    }

    func edges(for type: TypeDeclaration) -> [Relationship] {
        propertyEdges(for: type) + methodEdges(for: type) + typeAliasEdges(for: type)
    }

    private func propertyEdges(for type: TypeDeclaration) -> [Relationship] {
        var edges: [Relationship] = []
        for member in type.members where member.kind == .property || member.kind == .subscript {
            guard let typeRef = member.type else { continue }
            for (refName, ownership) in heldTypeNames(from: typeRef) {
                let targetId = resolveId(refName, member.location)
                guard targetId != type.id else { continue }
                edges.append(Relationship(
                    kind: ownership.kind,
                    source: type.id, target: targetId,
                    targetLabel: ownership.multiplicity, label: member.name,
                    origin: member.location?.filePath, originLine: member.location?.line))
            }
        }
        return edges
    }

    private func methodEdges(for type: TypeDeclaration) -> [Relationship] {
        var merger = RelationshipMerger()
        for member in type.members where member.kind == .method || member.kind == .initializer {
            let refs = ([member.type].compactMap { $0 }) + member.parameters.compactMap(\.type)
            for ref in refs {
                for refName in referencedTypeNames(from: ref) {
                    let targetId = resolveId(refName, member.location)
                    guard targetId != type.id else { continue }
                    merger.insert(Relationship(
                        kind: .dependency, source: type.id, target: targetId,
                        origin: member.location?.filePath, originLine: member.location?.line))
                }
            }
        }
        return merger.merged
    }

    private func typeAliasEdges(for type: TypeDeclaration) -> [Relationship] {
        guard type.kind == .typeAlias else { return [] }
        var edges: [Relationship] = []
        for ref in type.inheritedTypes {
            for refName in referencedTypeNames(from: ref) {
                let targetId = resolveId(refName, type.location)
                guard targetId != type.id else { continue }
                edges.append(Relationship(
                    kind: .dependency, source: type.id, target: targetId,
                    origin: type.location?.filePath, originLine: type.location?.line))
            }
        }
        return edges
    }

    /// Type names referenced by a `TypeReference` (incl. generic args and a compound's components), excluding
    /// names the language's `configuration` classifies as primitives, collection containers or ownership wrappers.
    func referencedTypeNames(from ref: TypeReference) -> [String] {
        heldTypeNames(from: ref).map(\.name)
    }

    private func heldTypeNames(
        from ref: TypeReference, through outer: ReferenceOwnership = .byValue
    ) -> [(name: String, ownership: ReferenceOwnership)] {
        let held = outer.holding(configuration.ownership(of: ref))
        var names: [(name: String, ownership: ReferenceOwnership)] = []
        if ref.componentTypes.isEmpty
            && !configuration.isPrimitive(ref.name) && !configuration.isCollectionType(ref.name)
            && configuration.ownership(wrapping: ref.name) == nil {
            names.append((ref.name, held))
        }
        for arg in ref.genericArguments + ref.componentTypes {
            names.append(contentsOf: heldTypeNames(from: arg, through: held))
        }
        return names
    }
}
