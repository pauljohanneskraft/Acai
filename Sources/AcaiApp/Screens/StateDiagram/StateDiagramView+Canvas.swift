import SwiftUI
import AcaiDiagram
import AcaiDiff
import AcaiRender

// Canvas content for `StateDiagramView`, kept in its own file only to stay under that file's own
// type-body-length limit — same pattern used for `SequenceDiagramSidebar+Inspector.swift`.
extension StateDiagramView {
    // MARK: - Canvas

    var canvasContent: some View {
        let layout = viewModel.layout
        let rotors = viewModel.rotorPlan
        return PannableCanvas(
            model: viewModel,
            scale: $canvasScale,
            offset: $canvasOffset,
            activeDragCanvasLocation: activeDragCanvasLocation,
            autoPanController: canvasAutoPanController,
            onViewportSizeChange: { canvasViewportSize = $0 },
            content: { viewport in
                ZStack(alignment: .topLeading) {
                    DiagramEdgeLayer(
                        edges: layout.edges.compactMap { edge in
                            layout.relationshipEdge(for: edge, strokeColor: viewModel.transitionDeltaColor(edge))
                        },
                        viewport: viewport, rotors: rotors, rotorNamespace: rotorNamespace
                    )
                    DiagramNodeLayer(
                        nodes: layout.nodes, viewport: viewport, draggedIDs: dragStartPositions.keys, rect: \.rect
                    ) { node in
                        stateNode(node, rotors: rotors)
                    }
                    ForEach(layout.edges) { edge in
                        transitionTapTarget(edge, layout: layout, rotors: rotors)
                    }
                }
            }
        )
        .diagramRotors(rotors, in: rotorNamespace) { target in
            canvasOffset = CanvasCentering(viewport: canvasViewportSize, scale: canvasScale)
                .offset(revealing: target.frame, from: canvasOffset)
        }
        // Overlay inside the canvas (not a sibling spanning the inspector column too), so it doesn't
        // render on top of the inspector when open — same as the other diagram types.
        .overlay(alignment: .topTrailing) {
            CompareOverlayButton(diagram: diagram, isPresented: isComparePresented)
        }
    }

    func stateNode(_ node: StateLayoutModel.NodeFrame, rotors: DiagramRotorPlan) -> some View {
        StateNodeView(
            state: node.state,
            isSelected: viewModel.selectedNodeIDs.contains(node.id)
        )
        .frame(width: node.rect.width, height: node.rect.height)
        .deltaBadge(viewModel.stateDeltaStatus(node.id))
        .diagramNodeAccessibility(
            DiagramElementDescription(state: node.state, delta: viewModel.stateDeltaStatus(node.id)),
            identifier: "diagram.stateNode.\(node.state.name)",
            isSelected: viewModel.selectedNodeIDs.contains(node.id),
            onSelect: { viewModel.selectNode(node.id, extending: false) },
            onShowDetails: { showDetails(forState: node.id) }
        )
        .diagramRotorMember(id: node.id, in: rotors, namespace: rotorNamespace)
        .position(x: node.rect.midX, y: node.rect.midY)
        .onTapGesture(count: 2) {
            showDetails(forState: node.id)
        }
        .diagramNodeInteraction(
            id: node.id,
            model: viewModel,
            dragStartPositions: $dragStartPositions,
            activeDragCanvasLocation: $activeDragCanvasLocation,
            onCommit: canvasActions.savePositions
        )
    }

    /// An invisible tap strip over a transition arrow, selecting it for the Inspector tab —
    /// same rationale as `SequenceDiagramView.messageTapTarget`, sized to a full 44pt hit area.
    func transitionTapTarget(
        _ edge: StateLayoutModel.EdgeLayout, layout: StateLayoutModel, rotors: DiagramRotorPlan
    ) -> some View {
        let midpoint: CGPoint = {
            guard let from = layout.frame(for: edge.from), let to = layout.frame(for: edge.to) else {
                return .zero
            }
            return CGPoint(x: (from.midX + to.midX) / 2, y: (from.midY + to.midY) / 2)
        }()
        let isSelected = viewModel.isSelectedTransition(at: edge.id)
        return RoundedRectangle(cornerRadius: 4)
            .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
            #if os(macOS)
            .cursorOnHover(.pointingHand)
            #endif
            .frame(width: 44, height: 44)
            .position(midpoint)
            .accessibilityElement()
            .accessibilityLabel(
                edge.label.map { Text(.app("View.StateDiagramView.TransitionLabel \($0)")) }
                    ?? Text(.app("View.StateDiagramView.Transition"))
            )
            .accessibilityValue(Text(verbatim: rotors.label(ofConnection: edge.accessibilityID)
                ?? viewModel.transitionDescription(edge).summary))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { toggleTransitionSelection(edge.id) }
            .accessibilityAction(named: Text(.app("View.DiagramNodeAccessibility.ShowDetails"))) {
                showDetails(forTransition: edge.id)
            }
            .diagramRotorMember(id: edge.accessibilityID, in: rotors, namespace: rotorNamespace)
            .onTapGesture(count: 2) {
                showDetails(forTransition: edge.id)
            }
            .onTapGesture(count: 1) {
                toggleTransitionSelection(edge.id)
            }
    }

    private func toggleTransitionSelection(_ id: Int) {
        let wasSelected = viewModel.isSelectedTransition(at: id)
        viewModel.clearSelection()
        viewModel.selectTransition(at: wasSelected ? nil : id)
    }

    private func showDetails(forTransition id: Int) {
        viewModel.clearSelection()
        viewModel.selectTransition(at: id)
        sidebarTab = .inspector
        showSidebar = true
    }

    private func showDetails(forState id: String) {
        viewModel.selectNode(id, extending: false)
        sidebarTab = .inspector
        showSidebar = true
    }
}
