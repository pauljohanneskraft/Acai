import Foundation

/// The slice of `FreeformDiagramViewModel` that the freeform editing collaborators
/// (``SequenceEditor``, ``StateMachineEditor``, ``TypeMemberEditor``, ``SelectionClipboard``)
/// operate on. Keeping them behind this seam means each owns one editing domain without depending
/// on the whole view model, and each can be unit-tested against a lightweight stub.
@MainActor
protocol FreeformEditingContext: AnyObject {
    var nodes: [FreeformDiagram.Node] { get set }
    var edges: [FreeformDiagram.Edge] { get set }
    var selectedNodeIDs: Set<String> { get set }
    var selectedEdgeID: String? { get set }
    /// Selected node ids in click order — drives "first selected → second selected" direction.
    var selectionOrder: [String] { get }

    // Requirements, not extension defaults, so an index-backed conformer is reached through `any`.
    func node(_ id: String) -> FreeformDiagram.Node?
    func indexOfNode(_ id: String) -> Int?

    func recordUndo(coalescingKey: AnyHashable?)
    func save(_ timing: DiagramSaveTiming)
    /// Remove the given nodes and any edges touching them, dropping them from the selection.
    func removeNodes(_ ids: Set<String>)
}

extension FreeformEditingContext {
    func save() {
        save(.immediate)
    }

    /// Edits that coalesce into one undo step also coalesce into one write.
    func save(coalescingKey: AnyHashable?) {
        save(coalescingKey == nil ? .immediate : .debounced)
    }

    func node(_ id: String) -> FreeformDiagram.Node? {
        guard let index = indexOfNode(id) else { return nil }
        return nodes[index]
    }

    func indexOfNode(_ id: String) -> Int? {
        nodes.firstIndex { $0.id == id }
    }

    /// The guard runs before `recordUndo`, so a missing or wrong-kind node records no empty undo step.
    func updateTypeContent(
        _ id: String,
        coalescingKey: AnyHashable? = nil,
        _ mutate: (inout FreeformDiagram.Node.TypeContent) -> Void
    ) {
        guard let idx = indexOfNode(id),
              case .type(var content) = nodes[idx].content else { return }
        recordUndo(coalescingKey: coalescingKey)
        mutate(&content)
        nodes[idx].content = .type(content)
        save(coalescingKey: coalescingKey)
    }
}
