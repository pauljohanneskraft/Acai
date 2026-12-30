import Foundation

extension FreeformDiagram {
    /// A named, timestamped snapshot of one freeform diagram's full node/edge state. Deliberately
    /// not version control — no branching or diffing, just save/restore/delete of whole snapshots.
    public struct Checkpoint: Identifiable, Codable, Hashable, Sendable {
        public var id: UUID = UUID()
        public var name: String
        public var createdDate: Date = Date()
        public var nodes: [Node]
        public var edges: [Edge]

        public init(id: UUID = UUID(), name: String, createdDate: Date = Date(), nodes: [Node], edges: [Edge]) {
            self.id = id
            self.name = name
            self.createdDate = createdDate
            self.nodes = nodes
            self.edges = edges
        }
    }
}

extension FreeformDiagram {
    public mutating func saveCheckpoint(named name: String) {
        checkpoints.append(Checkpoint(name: name, nodes: nodes, edges: edges))
    }

    public mutating func restoreCheckpoint(_ id: Checkpoint.ID) {
        guard let checkpoint = checkpoints.first(where: { $0.id == id }) else { return }
        nodes = checkpoint.nodes
        edges = checkpoint.edges
    }

    public mutating func deleteCheckpoint(_ id: Checkpoint.ID) {
        checkpoints.removeAll { $0.id == id }
    }
}
