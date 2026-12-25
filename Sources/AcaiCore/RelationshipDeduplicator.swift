/// Collapses a relationship list to its canonical edges: merges exact duplicates, then folds weaker
/// inferred edges into a stronger relationship that already covers the same ordered pair.
struct RelationshipDeduplicator {
    private struct Pair: Hashable {
        let source: String
        let target: String

        init(_ edge: Relationship) {
            source = edge.source
            target = edge.target
        }
    }

    func reduced(_ relationships: [Relationship]) -> [Relationship] {
        var merger = RelationshipMerger()
        for relationship in relationships { merger.insert(relationship) }
        return foldingRedundantEdges(merger.merged)
    }

    /// The first of a pair's strongest edges takes over the origins of the weaker ones it covers.
    private func foldingRedundantEdges(_ relationships: [Relationship]) -> [Relationship] {
        var strongest: [Pair: (offset: Int, strength: Int)] = [:]
        for (offset, edge) in relationships.enumerated() {
            guard let strength = edge.kind.strength, strength > strongest[Pair(edge)]?.strength ?? -1 else { continue }
            strongest[Pair(edge)] = (offset, strength)
        }

        var foldedOrigins: [Int: [Relationship.Origin]] = [:]
        var kept: [Int] = []
        for (offset, edge) in relationships.enumerated() {
            if let strength = edge.kind.strength, let cover = strongest[Pair(edge)], cover.strength > strength {
                foldedOrigins[cover.offset, default: []] += edge.origins
            } else {
                kept.append(offset)
            }
        }
        return kept.map { relationships[$0].addingOrigins(foldedOrigins[$0] ?? []) }
    }
}

private extension Relationship.Kind {
    /// An edge covers the weaker ones of its pair; `nil` neither covers nor is covered.
    var strength: Int? {
        switch self {
        case .inheritance, .conformance, .extension:
            2
        case .composition, .aggregation:
            1
        case .dependency:
            0
        case .association, .nesting:
            nil
        }
    }
}
