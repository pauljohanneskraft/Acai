/// Collects relationships into one edge per source, target and kind; the first keeps its labels and
/// takes on the origins of the rest.
struct RelationshipMerger {
    private struct Key: Hashable {
        let source: String
        let target: String
        let kind: Relationship.Kind
    }

    private var edges: [Relationship] = []
    private var origins: [[Relationship.Origin]] = []
    private var offsetByKey: [Key: Int] = [:]

    mutating func insert(_ edge: Relationship) {
        let key = Key(source: edge.source, target: edge.target, kind: edge.kind)
        if let offset = offsetByKey[key] {
            origins[offset] += edge.origins
        } else {
            offsetByKey[key] = edges.count
            edges.append(edge)
            origins.append(edge.origins)
        }
    }

    var merged: [Relationship] {
        zip(edges, origins).map { edge, origins in
            var merged = edge
            let further = origins.uniqued().filter { $0 != edge.primaryOrigin }
            merged.furtherOrigins = further.isEmpty ? nil : further
            return merged
        }
    }
}
