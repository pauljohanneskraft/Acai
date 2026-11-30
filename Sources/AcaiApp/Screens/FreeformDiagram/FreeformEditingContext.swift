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

    /// A requirement, not just an extension default, so a conformer backed by an id index
    /// resolves a node without scanning.
    func node(_ id: String) -> FreeformDiagram.Node?
    /// The node's offset in `nodes`, for a caller that mutates it in place.
    func indexOfNode(_ id: String) -> Int?

    func recordUndo(coalescingKey: AnyHashable?)
    func save()
    /// Remove the given nodes and any edges touching them, dropping them from the selection.
    func removeNodes(_ ids: Set<String>)
}

extension FreeformEditingContext {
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
        save()
    }
}
