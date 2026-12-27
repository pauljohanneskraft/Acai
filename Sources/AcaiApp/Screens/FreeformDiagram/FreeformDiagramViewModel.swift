import Combine
import SwiftUI
import AcaiCore
import AcaiRender
#if os(macOS)
import AppKit
#endif

@MainActor
final class FreeformDiagramViewModel: ObservableObject, DiagramHistoryHosting, CanvasInteraction,
    FreeformEditingContext {
    var diagramID: UUID?
    weak var browserModel: ProjectBrowserViewModel?

    // MARK: - Editing collaborators
    //
    // Each owns one editing domain over the shared nodes/edges (via `FreeformEditingContext`), so
    // this view model stays the canvas / history / selection / persistence facade the views observe.

    lazy var sequence = SequenceEditor(context: self)
    lazy var state = StateMachineEditor(context: self)
    lazy var members = TypeMemberEditor(context: self)
    lazy var clipboard = SelectionClipboard(context: self)

    @Published var nodes: [FreeformDiagram.Node] = [] {
        didSet {
            nodeStore.invalidate()
            rotorPlanCache.invalidate()
        }
    }
    @Published var edges: [FreeformDiagram.Edge] = [] { didSet { rotorPlanCache.invalidate() } }
    let rotorPlanCache = DiagramRotorPlanCache()
    @Published var isMultiSelectActive = false
    @Published var selectedNodeIDs: Set<String> = [] {
        didSet {
            selectionOrder.removeAll { !selectedNodeIDs.contains($0) }
            for id in selectedNodeIDs where !selectionOrder.contains(id) {
                selectionOrder.append(id)
            }
        }
    }
    /// Selected node ids in the order they were selected. Edge/message creation reads this so
    /// "first selected → second selected" determines the arrow direction (a `Set` alone would
    /// make the direction random).
    @Published private(set) var selectionOrder: [String] = []
    @Published var selectedEdgeID: String?
    @Published var selectionRect: CGRect?
    /// When set, the user is in "draw relationship" mode: dragging from a node creates an edge.
    @Published var pendingRelationshipKind: Relationship.Kind?
    @Published var relationshipDragSourceID: String?
    /// Canvas coordinates.
    @Published var relationshipDragEndpoint: CGPoint?

    /// Updated by `GeometryReader`.
    private(set) var measuredNodeSizes: [String: CGSize] = [:] { didSet { rotorPlanCache.invalidate() } }
    /// Counts the purges of `measuredNodeSizes`; the view measures every node again for each one.
    private(set) var measurementPass = 0
    private var memoryPressureObservation: AnyCancellable?

    // MARK: - Undo / Redo

    struct DiagramSnapshot: Equatable, Sendable {
        var nodes: [FreeformDiagram.Node]
        var edges: [FreeformDiagram.Edge]
    }

    /// Backs Cmd+Z / Shift+Cmd+Z.
    let history = DiagramHistoryManager<DiagramSnapshot>()

    var historySnapshot: DiagramSnapshot {
        get { DiagramSnapshot(nodes: nodes, edges: edges) }
        set {
            nodes = newValue.nodes
            edges = newValue.edges
        }
    }

    func persistAfterHistoryChange() { save() }

    let nodeStore = FreeformNodeStore()
    private let fallbackNodeSize = CGSize(width: 120, height: 60)

    init() {}

    func configure(diagramID: UUID, browserModel: ProjectBrowserViewModel) {
        self.diagramID = diagramID
        self.browserModel = browserModel
        observe(browserModel.store.memoryPressure)
        loadFromStore()
    }

    func observe(_ memoryPressure: MemoryPressureSource) {
        memoryPressureObservation = memoryPressure.observe { [weak self] in self?.purgeMeasuredSizes() }
    }

    private func purgeMeasuredSizes() {
        objectWillChange.send()
        measurementPass += 1
        measuredNodeSizes = [:]
    }

    func updateMeasuredSizes(_ measured: [String: CGSize]) {
        // The edges on screen were drawn from fallback sizes since the purge.
        if measurementPass > 0, measuredNodeSizes.isEmpty { objectWillChange.send() }
        measuredNodeSizes.merge(measured) { $1 }
    }

    private func loadFromStore() {
        guard let diagramID, let diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        nodes = diagram.nodes
        edges = diagram.edges
        // Reloading replaces the whole diagram, so any in-memory undo history is now stale.
        history.clear()
    }

    // MARK: - Canvas Layers

    var containerLayerNodes: [FreeformDiagram.Node] {
        nodes.filter(\.isResizable).sorted { $0.drawOrder < $1.drawOrder }
    }

    /// Lifelines and fragments render through the sequence layer, not here.
    var regularLayerNodes: [FreeformDiagram.Node] {
        nodes.filter { !$0.isResizable && $0.content.canvasBehavior.rendersAsFreeNode }
            .sorted { $0.drawOrder < $1.drawOrder }
    }

    // MARK: - Node CRUD

    @discardableResult
    func addNode(kind: FreeformDiagramNodeKind, name: String, at position: CGPoint) -> String {
        recordUndo()
        let node = makeNode(kind: kind, name: name, at: position)
        nodes.append(node)
        save()
        return node.id
    }

    private func makeNode(
        id: String = UUID().uuidString, kind: FreeformDiagramNodeKind, name: String, at position: CGPoint
    ) -> FreeformDiagram.Node {
        FreeformDiagram.Node(
            id: id,
            name: name,
            content: FreeformDiagram.Node.Content.makeDefault(for: kind),
            positionX: Double(position.x),
            positionY: Double(position.y)
        )
    }

    func removeNode(_ nodeID: String) {
        recordUndo()
        removeNodes([nodeID])
        save()
    }

    /// Does **not** record undo or save — callers own that so a batch removal is one undo step.
    func removeNodes(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        nodes.removeAll { ids.contains($0.id) }
        edges.removeAll { ids.contains($0.sourceNodeID) || ids.contains($0.targetNodeID) }
        selectedNodeIDs.subtract(ids)
    }

    var hasDeletableSelection: Bool {
        !selectedNodeIDs.isEmpty || selectedEdgeID != nil
    }

    /// Deletes the selected edge and/or all selected nodes as a single undoable action.
    func deleteSelection() {
        guard hasDeletableSelection else { return }
        recordUndo()
        if let edgeID = selectedEdgeID {
            edges.removeAll { $0.id == edgeID }
            selectedEdgeID = nil
        }
        removeNodes(selectedNodeIDs)
        save()
    }

    /// Materializes the current selection into a new, independent freeform diagram containing
    /// exactly those nodes (and the edges between them), then navigates there — a diagram like
    /// any other, so it opens immediately for further editing, exporting or duplicating.
    func createDiagramFromSelection() {
        guard let diagramID, let browserModel else { return }
        guard let newID = browserModel.freeforms.createDiagramFromSelection(diagramID, selectedNodeIDs: selectedNodeIDs)
        else { return }
        browserModel.open(.freeformDiagram(newID))
    }

    func moveNode(_ nodeID: String, to position: CGPoint) {
        moveNodes([nodeID: position])
    }

    func moveNodes(_ positions: [String: CGPoint]) {
        var moved = nodes
        var didMove = false
        for (nodeID, position) in positions {
            guard let idx = indexOfNode(nodeID) else { continue }
            didMove = true
            moved[idx].positionX = Double(position.x)
            // Lifelines slide horizontally only — vertically they are pinned to the shared
            // header row, exactly like the generated sequence view.
            if case .lifeline = moved[idx].content {} else {
                moved[idx].positionY = Double(position.y)
            }
        }
        if didMove { nodes = moved }
    }

    func resizeNode(_ nodeID: String, width: CGFloat, height: CGFloat) {
        if let idx = indexOfNode(nodeID) {
            nodes[idx].width = max(80, Double(width))
            nodes[idx].height = max(50, Double(height))
        }
    }

    func moveNodeHigher(_ nodeID: String) {
        guard let idx = indexOfNode(nodeID) else { return }
        let isContainer = nodes[idx].isResizable
        let siblings = nodes.filter { $0.isResizable == isContainer && $0.id != nodeID }
        let maxOrder = siblings.map(\.drawOrder).max() ?? 0
        guard nodes[idx].drawOrder <= maxOrder else { return }
        recordUndo()
        nodes[idx].drawOrder = maxOrder + 1
        save()
    }

    func moveNodeLower(_ nodeID: String) {
        guard let idx = indexOfNode(nodeID) else { return }
        let isContainer = nodes[idx].isResizable
        let siblings = nodes.filter { $0.isResizable == isContainer && $0.id != nodeID }
        let minOrder = siblings.map(\.drawOrder).min() ?? 0
        guard nodes[idx].drawOrder >= minOrder else { return }
        recordUndo()
        nodes[idx].drawOrder = minOrder - 1
        save()
    }

    func updateNode(_ nodeID: String, name: String? = nil, kind: FreeformDiagramNodeKind? = nil) {
        if let idx = indexOfNode(nodeID) {
            recordUndo()
            if let name { nodes[idx].name = name }
            if let kind {
                // When switching between type kinds, preserve existing members.
                switch (nodes[idx].content, kind) {
                case (.type(var existing), .type(let newTK)):
                    existing.typeKind = newTK
                    nodes[idx].content = .type(existing)
                default:
                    nodes[idx].content = FreeformDiagram.Node.Content.makeDefault(for: kind)
                }
            }
            save()
        }
    }

    // MARK: - Edge CRUD

    func addEdge(from sourceID: String, to targetID: String, kind: Relationship.Kind) {
        recordUndo()
        var edge = FreeformDiagram.Edge(sourceNodeID: sourceID, targetNodeID: targetID, kind: kind)
        // An edge between two lifelines is a sequence message: SequenceEditor owns that rule and
        // stamps the next time-order / synchronous kind (both editable in the inspector).
        sequence.reclassify(&edge)
        edges.append(edge)
        save()
    }

    func removeEdge(_ edgeID: String) {
        recordUndo()
        edges.removeAll { $0.id == edgeID }
        if selectedEdgeID == edgeID { selectedEdgeID = nil }
        save()
    }

    func updateEdge(_ edgeID: String, sourceID: String, targetID: String, kind: Relationship.Kind) {
        guard let idx = edges.firstIndex(where: { $0.id == edgeID }) else { return }
        recordUndo()
        edges[idx].sourceNodeID = sourceID
        edges[idx].targetNodeID = targetID
        edges[idx].kind = kind
        // A message exists iff between two lifelines: re-pointing onto two lifelines promotes the
        // edge to a message, re-pointing away demotes it (same undo step). SequenceEditor owns
        // that rule so the canvas and inspector classify the edge consistently.
        sequence.reclassify(&edges[idx])
        save()
    }

    // MARK: - Point-and-Place Insertion

    /// The next canvas tap commits the node here — see `commitPlacement(at:)`.
    @Published private(set) var pendingPlacement: FreeformDiagramNodeKind?

    /// `.place` shows `FreeformBottomToolbar`'s catalog strip above the compact bottom bar.
    enum BottomBarMode: Hashable { case select, place }
    @Published var bottomBarMode: BottomBarMode = .select {
        didSet {
            if bottomBarMode == .select { cancelPlacement() }
        }
    }

    /// Whether the pending placement came from the bottom bar's one-shot Note button.
    private var isAddingNote = false
    /// A just-placed note whose text field takes the keyboard once the inspector shows it.
    @Published private(set) var noteAwaitingTextFocus: String?

    func beginPlacement(kind: FreeformDiagramNodeKind) {
        isAddingNote = false
        pendingPlacement = kind
    }

    func beginAddingNote() {
        beginPlacement(kind: .note)
        isAddingNote = true
        bottomBarMode = .place
    }

    func cancelPlacement() {
        pendingPlacement = nil
        guard isAddingNote else { return }
        isAddingNote = false
        bottomBarMode = .select
    }

    func noteTextDidTakeFocus() {
        noteAwaitingTextFocus = nil
    }

    /// The node the next placement tap would insert, for previewing it under the pointer or pencil.
    var placementPreview: FreeformDiagram.Node? {
        pendingPlacement.map { makeNode(id: "placementPreview", kind: $0, name: $0.defaultNodeName, at: .zero) }
    }

    /// Routes through `addNode(kind:name:at:)` — the same choke point drag-drop and the context
    /// menu use — so undo keeps working identically.
    @discardableResult
    func commitPlacement(at position: CGPoint) -> Bool {
        guard let kind = pendingPlacement else { return false }
        let opensNoteText = isAddingNote
        cancelPlacement()
        let nodeID = addNode(kind: kind, name: kind.defaultNodeName, at: position)
        if opensNoteText {
            selectNode(nodeID, extending: false)
            noteAwaitingTextFocus = nodeID
        }
        return true
    }

    // MARK: - Connection Tools (relationships / messages / transitions)

    /// The most recently used connection tool, defaulting to a plain association so the
    /// quick-add slot always has something sensible to offer before the user has added any edge.
    /// See `FreeformDiagramViewModel+ConnectionTool.swift` for `ConnectionTool` itself and the
    /// methods that read/apply it.
    @Published var lastUsedConnectionTool: ConnectionTool = .relationship(.association)

    // MARK: - Selection

    /// Drives the shared `selectAll` / marquee defaults on `CanvasInteraction`.
    var allNodeIDs: [String] { nodes.map(\.id) }

    // Selection uses the shared `CanvasInteraction` defaults; this hook drops the freeform-only
    // selected edge whenever the node selection is replaced (click, marquee, select-all, clear),
    // so a node and an edge can never appear selected at once.
    func selectionWillReplace() {
        selectedEdgeID = nil
    }

    // MARK: - Persistence

    func save() {
        guard let diagramID, var diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        diagram.nodes = nodes
        diagram.edges = edges
        browserModel?.freeforms.update(diagramID: diagramID, diagram: diagram)
    }

    func saveCanvasState(scale: CGFloat, offset: CGPoint) {
        guard let diagramID, var diagram = browserModel?.freeformDiagram(for: diagramID) else { return }
        diagram.nodes = nodes
        diagram.edges = edges
        diagram.canvasScale = Double(scale)
        diagram.canvasOffsetX = Double(offset.x)
        diagram.canvasOffsetY = Double(offset.y)
        browserModel?.freeforms.update(diagramID: diagramID, diagram: diagram)
    }

    // MARK: - Checkpoints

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

    // MARK: - Helpers

    func node(_ nodeID: String) -> FreeformDiagram.Node? {
        guard let index = indexOfNode(nodeID) else { return nil }
        return nodes[index]
    }

    func indexOfNode(_ nodeID: String) -> Int? {
        nodeStore.index(of: nodeID, in: nodes)
    }

    func nodePosition(_ nodeID: String) -> CGPoint? {
        guard let node = node(nodeID) else { return nil }
        return CGPoint(x: node.positionX, y: node.positionY)
    }

    /// `CanvasInteraction` size accessor (freeform diagrams compute this in `nodeSize`).
    func effectiveSize(for id: String) -> CGSize {
        nodeSize(id)
    }

    func nodeSize(_ nodeID: String) -> CGSize {
        guard let node = node(nodeID) else { return fallbackNodeSize }
        return nodeSize(of: node)
    }
}

extension FreeformDiagramViewModel {
    func nodeSize(of node: FreeformDiagram.Node) -> CGSize {
        if let w = node.width, let h = node.height {
            return CGSize(width: w, height: h)
        }
        if let measured = measuredNodeSizes[node.id] {
            return measured
        }
        switch node.content {
        case .type(let content):
            let lineHeight: CGFloat = 18
            let hasStereotype = content.stereotype != nil ||
                FreeformDiagram.Node.Content.type(content).stereotype != nil
            let headerHeight: CGFloat = hasStereotype ? 48 : 32
            let propHeight = CGFloat(max(content.properties.count, 1)) * lineHeight
            let methodHeight = CGFloat(max(content.methods.count, 1)) * lineHeight
            let caseHeight = content.enumCases.isEmpty ? 0 : CGFloat(content.enumCases.count) * lineHeight
            let padding: CGFloat = 16
            let height = headerHeight + propHeight + methodHeight + caseHeight + 3 + padding
            let allNames = [node.name] + content.properties.map(\.name)
                + content.methods.map(\.name)
            let maxChars = allNames.map(\.count).max() ?? 10
            let width = max(180, CGFloat(maxChars) * 7.5 + 28)
            return CGSize(width: min(width, 400), height: height)
        case .note(let text):
            let lines = max(text.components(separatedBy: .newlines).count, 2)
            let width = max(140, CGFloat(max(node.name.count, text.count / max(lines, 1))) * 7.5 + 32)
            return CGSize(width: min(width, 300), height: CGFloat(lines) * 18 + 48)
        case .package, .boundary, .subsystem:
            let width = max(200, CGFloat(node.name.count) * 8.5 + 60)
            return CGSize(width: width, height: 150)
        case .lifeline:
            // Match the generated sequence view's header sizing exactly.
            return CGSize(
                width: SequenceLayoutModel.headerWidth(for: node.name),
                height: SequenceLayoutModel.headerHeight
            )
        case .state(let kind):
            // Match the generated state view's node sizing exactly.
            return StateLayoutModel.estimatedSize(
                for: .init(id: node.id, name: node.name, kind: kind)
            )
        case .method:
            // Match the generated call-graph node sizing (monospaced label box).
            let width = max(120, CGFloat(node.name.count) * 7 + 32)
            return CGSize(width: min(width, 320), height: 52)
        default:
            // Simple labeled elements (actor, use case, component, etc.)
            let width = max(100, CGFloat(node.name.count) * 8.5 + 40)
            return CGSize(width: width, height: 60)
        }
    }

    func nodeRect(_ nodeID: String) -> CGRect {
        guard let node = node(nodeID) else {
            return CGRect(
                x: -fallbackNodeSize.width / 2, y: -fallbackNodeSize.height / 2,
                width: fallbackNodeSize.width, height: fallbackNodeSize.height
            )
        }
        return nodeRect(of: node)
    }

    func nodeRect(of node: FreeformDiagram.Node) -> CGRect {
        let size = nodeSize(of: node)
        return CGRect(
            x: node.positionX - size.width / 2, y: node.positionY - size.height / 2,
            width: size.width, height: size.height
        )
    }
}
