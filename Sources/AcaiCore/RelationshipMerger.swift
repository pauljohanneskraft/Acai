/// Keeps the first edge per source, target and kind, with the origins of all of them.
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
            origins.append([])
        }
    }

    var merged: [Relationship] {
        zip(edges, origins).map { $0.addingOrigins($1) }
    }
}
