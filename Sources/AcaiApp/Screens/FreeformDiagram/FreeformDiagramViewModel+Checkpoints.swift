import Foundation

// MARK: - Checkpoints

extension FreeformDiagramViewModel {
    /// The diagram's saved checkpoints, newest first.
    var checkpoints: [FreeformDiagram.Checkpoint] {
        guard let diagramID else { return [] }
        return (browserModel?.freeformDiagram(for: diagramID)?.checkpoints ?? []).reversed()
    }

    func saveCheckpoint(named name: String) {
        guard let diagramID, var diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        diagram.nodes = nodes
        diagram.edges = edges
        diagram.saveCheckpoint(named: name)
        browserModel?.freeforms.update(diagramID: diagramID, diagram: diagram)
    }

    /// One undoable step.
    func restoreCheckpoint(_ checkpointID: FreeformDiagram.Checkpoint.ID) {
        guard let diagramID, var diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        recordUndo()
        diagram.restoreCheckpoint(checkpointID)
        nodes = diagram.nodes
        edges = diagram.edges
        browserModel?.freeforms.update(diagramID: diagramID, diagram: diagram)
    }

    func deleteCheckpoint(_ checkpointID: FreeformDiagram.Checkpoint.ID) {
        guard let diagramID, var diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        diagram.deleteCheckpoint(checkpointID)
        browserModel?.freeforms.update(diagramID: diagramID, diagram: diagram)
    }
}
