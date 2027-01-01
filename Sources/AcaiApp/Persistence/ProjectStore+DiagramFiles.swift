import Foundation

// Diagram persistence, routed through one writer per kind so a burst of saves coalesces. Kept
// out of `ProjectStore.swift` only to stay under that type's own body-length limit.
extension ProjectStore {

    func generatedDiagramURL(_ diagramID: UUID) -> URL {
        diagramsDir.appendingPathComponent("generated_\(diagramID.uuidString).json")
    }

    func freeformDiagramURL(_ diagramID: UUID) -> URL {
        diagramsDir.appendingPathComponent("freeform_\(diagramID.uuidString).json")
    }

    func saveGeneratedDiagram(_ diagram: GeneratedDiagram) {
        generatedDiagrams[diagram.id] = diagram
        do {
            try generatedDiagramWriter.writeNow(diagram, to: generatedDiagramURL(diagram.id))
        } catch {
            reportFailedSave(ofDiagramNamed: diagram.name, error)
        }
    }

    /// On disk when it returns, so that a project never names a new diagram that has no file.
    func saveFreeformDiagram(_ diagram: FreeformDiagram) {
        freeformDiagrams[diagram.id] = diagram
        do {
            try freeformDiagramWriter.writeNow(diagram, to: freeformDiagramURL(diagram.id))
        } catch {
            reportFailedSave(ofDiagramNamed: diagram.name, error)
        }
    }

    /// The same save for changes a user produces in a burst — stepping through search matches
    /// recentres the canvas on every match. The in-memory diagram updates at once; the encode and
    /// the file write happen off the main actor once the burst stops.
    func saveGeneratedDiagramDebounced(_ diagram: GeneratedDiagram) {
        generatedDiagrams[diagram.id] = diagram
        let name = diagram.name
        generatedDiagramWriter.schedule(
            diagram.id, to: generatedDiagramURL(diagram.id), timing: .debounced,
            latest: { [weak self] in self?.generatedDiagrams[diagram.id] },
            onFailure: { [weak self] error in
                self?.reportFailedSave(ofDiagramNamed: name, error)
            }
        )
    }

    /// Updates the diagram in memory at once; the encode and the file write happen off the main actor.
    func saveFreeformDiagram(_ diagram: FreeformDiagram, timing: DiagramSaveTiming) {
        freeformDiagrams[diagram.id] = diagram
        let name = diagram.name
        freeformDiagramWriter.schedule(
            diagram.id, to: freeformDiagramURL(diagram.id), timing: timing,
            latest: { [weak self] in self?.freeformDiagrams[diagram.id] },
            onFailure: { [weak self] error in
                self?.reportFailedSave(ofDiagramNamed: name, error)
            }
        )
    }

    private func reportFailedSave(ofDiagramNamed name: String, _ error: any Error) {
        report(.app("Error.ProjectStore.SaveDiagram \(name) \(error.localizedDescription)"))
    }

    /// Synchronous, for an app about to be suspended or terminated.
    func saveWaitingDiagrams() {
        activityCenter.holdBackgroundTime {
            generatedDiagramWriter.flushNow()
            freeformDiagramWriter.flushNow()
        }
    }

}
