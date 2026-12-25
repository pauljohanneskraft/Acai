/// Collapses a relationship list to its canonical edges: merges exact duplicates, then drops weaker
/// inferred edges where a stronger explicit relationship already covers the same ordered pair.
struct RelationshipDeduplicator {

    func reduced(_ relationships: [Relationship]) -> [Relationship] {
        deduplicated(withoutRedundantEdges(relationships))
    }

    private func deduplicated(_ relationships: [Relationship]) -> [Relationship] {
        var merger = RelationshipMerger()
        for relationship in relationships { merger.insert(relationship) }
        return merger.merged
    }

    /// Drops weaker inferred edges when a stronger relationship already covers the pair.
    /// Priority: inheritance/conformance/extension > composition/aggregation > dependency.
    private func withoutRedundantEdges(_ relationships: [Relationship]) -> [Relationship] {
        var strongPairs = Set<String>()
        var mediumPairs = Set<String>()
        for rel in relationships {
            let key = "\(rel.source)→\(rel.target)"
            switch rel.kind {
            case .inheritance, .conformance, .extension:
                strongPairs.insert(key)
            case .composition, .aggregation:
                mediumPairs.insert(key)
            default:
                break
            }
        }
        return relationships.filter { rel in
            let key = "\(rel.source)→\(rel.target)"
            switch rel.kind {
            case .composition, .aggregation:
                return !strongPairs.contains(key)
            case .dependency:
                return !strongPairs.contains(key) && !mediumPairs.contains(key)
            default:
                return true
            }
        }
    }
}
