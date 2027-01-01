import SwiftUI
import AcaiCore
import AcaiDiagram
import AcaiDiff
import AcaiRender
import AcaiQuality
import UniformTypeIdentifiers

/// Movement-only view for a generated package (module-dependency) diagram. Derives the diagram
/// from the artifact and lets the user drag module nodes, on the shared canvas layer
/// (`PannableCanvas`, drag gesture, undo/redo) like the state view. Modules render as UML package
/// shapes (the same `ContainerNodeView` the freeform editor uses) tinted by their distance from
/// the main sequence; dependencies are dashed arrows whose thickness encodes their weight. All
/// numeric coupling metrics live in the inspector sidebar, never on the canvas.
struct PackageDiagramView: View {
    let diagram: GeneratedDiagram
    let artifact: CodeArtifact
    let codebase: Codebase
    let isComparePresented: Binding<Bool>
    let comparisonArtifact: CodeArtifact?

    @EnvironmentObject private var model: ProjectBrowserViewModel
    @Environment(\.comparisonIdentity) private var comparisonIdentity
    @StateObject private var viewModel: PackageDiagramViewModel

    @State private var canvasScale: CGFloat
    @State private var canvasOffset: CGPoint
    @State private var dragStartPositions: [String: CGPoint] = [:]
    @State private var activeDragCanvasLocation: CGPoint?
    @State private var canvasAutoPanController = EdgeAutoPanController()
    @State private var showSidebar = false
    @State private var sidebarTab: DiagramSidebarTab = .settings
    @State private var canvasViewportSize = CGSize(width: 900, height: 600)
    @Namespace private var rotorNamespace

    init(
        diagram: GeneratedDiagram, artifact: CodeArtifact, codebase: Codebase,
        isComparePresented: Binding<Bool>, comparisonArtifact: CodeArtifact? = nil
    ) {
        self.diagram = diagram
        self.artifact = artifact
        self.codebase = codebase
        self.isComparePresented = isComparePresented
        self.comparisonArtifact = comparisonArtifact
        self._viewModel = StateObject(wrappedValue: PackageDiagramViewModel(
            artifact: artifact,
            filter: diagram.packageDiagramFilter,
            restoredPositions: diagram.nodePositions.mapValues(\.cgPoint),
            comparisonArtifact: comparisonArtifact
        ))
        self._canvasScale = State(initialValue: CGFloat(diagram.canvasScale))
        self._canvasOffset = State(initialValue: CGPoint(x: diagram.canvasOffsetX, y: diagram.canvasOffsetY))
    }

    var body: some View {
        sidebarPresentedCanvas
            .toolbar { toolbarContent }
            .diagramCanvasLifecycle(
                title: diagram.name, model: viewModel, onSave: canvasActions.savePositions,
                onCenter: canvasActions.fitToView
            )
            .onChange(of: comparisonIdentity) { _, _ in
                viewModel.updateComparison(artifact: artifact, comparison: comparisonArtifact)
            }
    }

    private var sidebarPresentedCanvas: some View {
        canvasContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .diagramInspector(
                isPresented: $showSidebar, title: Text(.app("View.PackageDiagramView.PackageDiagram"))
            ) { sidebar }
    }

    /// Save as Freeform/Export Image move into the Settings tab; the Inspector tab becomes
    /// selection-scoped (`PackageDiagramInspector`), with `onSelect` letting a related-module row
    /// jump the canvas selection there directly.
    private var sidebar: PackageDiagramSidebar {
        PackageDiagramSidebar(
            diagram: viewModel.diagram,
            selectedNodeIDs: viewModel.selectedNodeIDs,
            filter: filterBinding,
            codebaseID: codebase.id,
            tab: $sidebarTab,
            onSelect: { viewModel.selectNode($0, extending: false) },
            onSaveAsFreeform: canvasActions.saveAsFreeform,
            onExportImage: canvasActions.exportImage,
            deltaStatus: { viewModel.nodeDeltaStatus(id: $0) }
        )
    }

    private var filterBinding: Binding<AcaiQuality.Selector?> {
        Binding(
            get: { viewModel.filter },
            set: { newValue in
                model.diagrams.updatePackageDiagramFilter(diagramID: diagram.id, filter: newValue)
                viewModel.applyFilter(newValue)
            }
        )
    }

    // MARK: - Canvas

    private var canvasContent: some View {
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
                    ForEach(layout.projectBoxes) { box in
                        GroupingBoxView(label: box.label)
                            .frame(width: box.rect.width, height: box.rect.height)
                            .groupingBoxReadingOrder(id: box.rotorID, in: rotors)
                            .position(x: box.rect.midX, y: box.rect.midY)
                    }
                    packageEdges(layout, in: viewport, rotors: rotors)
                    DiagramNodeLayer(
                        nodes: layout.nodes, viewport: viewport, draggedIDs: dragStartPositions.keys, rect: \.rect
                    ) { node in
                        moduleNode(node, rotors: rotors)
                    }
                }
            }
        )
        .diagramRotors(rotors, in: rotorNamespace) { target in
            canvasOffset = CanvasCentering(viewport: canvasViewportSize, scale: canvasScale)
                .offset(revealing: target.frame, from: canvasOffset)
        }
        .overlay {
            if viewModel.isEmpty {
                DiagramEmptyScopeOverlay(reason: viewModel.emptyReason) {
                    ContentUnavailableView {
                        Label(.app("View.PackageDiagramView.NoModules"), systemImage: "shippingbox")
                    } description: {
                        Text(.app("View.PackageDiagramView.NoModulesDetail"))
                    }
                } onUndo: {
                    filterBinding.wrappedValue = nil
                }
            }
        }
        // Overlay inside the canvas (not a sibling spanning the inspector column too), so it doesn't
        // render on top of the inspector when open — same as PannableCanvas's zoom indicator.
        .overlay(alignment: .topTrailing) {
            CompareOverlayButton(diagram: diagram, isPresented: isComparePresented)
        }
    }

    private func packageEdges(
        _ layout: PackageLayoutModel, in viewport: CanvasViewport, rotors: DiagramRotorPlan
    ) -> some View {
        DiagramEdgeLayer(
            edges: layout.edges.compactMap { edge in
                layout.relationshipEdge(
                    for: edge, strokeColor: viewModel.edgeDeltaColor(from: edge.from, to: edge.to))
            },
            viewport: viewport, rotors: rotors, rotorNamespace: rotorNamespace
        )
    }

    private func showDetails(for id: String) {
        viewModel.selectNode(id, extending: false)
        sidebarTab = .inspector
        showSidebar = true
    }

    private func moduleNode(_ node: PackageLayoutModel.NodeFrame, rotors: DiagramRotorPlan) -> some View {
        ContainerNodeView(
            name: node.node.moduleName,
            stereotype: "package",
            style: .package,
            isSelected: viewModel.selectedNodeIDs.contains(node.id),
            size: node.rect.size,
            fillColor: Color(hex: node.node.zoneColorHex)
        )
        .frame(width: node.rect.width, height: node.rect.height)
        .deltaBorder(viewModel.nodeDeltaColor(id: node.id))
        .deltaBadge(viewModel.nodeDeltaStatus(id: node.id))
        .diagramNodeAccessibility(
            DiagramElementDescription(packageNode: node.node, delta: viewModel.nodeDeltaStatus(id: node.id)),
            identifier: "diagram.containerNode.\(node.node.name)",
            isSelected: viewModel.selectedNodeIDs.contains(node.id),
            onSelect: { viewModel.selectNode(node.id, extending: false) },
            onShowDetails: { showDetails(for: node.id) }
        )
        .diagramRotorMember(id: node.id, in: rotors, namespace: rotorNamespace)
        .position(x: node.rect.midX, y: node.rect.midY)
        .onTapGesture(count: 2) {
            showDetails(for: node.id)
        }
        .diagramNodeInteraction(
            id: node.id,
            model: viewModel,
            dragStartPositions: $dragStartPositions,
            activeDragCanvasLocation: $activeDragCanvasLocation,
            onCommit: canvasActions.savePositions
        )
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            UndoRedoToolbarButtons(model: viewModel, onChange: canvasActions.savePositions)
            #if !os(macOS)
            MultiSelectToggleButton(model: viewModel)
            #endif

            Button(action: canvasActions.fitToView) {
                Label(.app("View.PackageDiagramView.FitView"), systemImage: "rectangle.dashed")
            }
            .help(.app("View.PackageDiagramView.FitDiagramVisibleCanvas"))
            .keyboardShortcut(.fitToView)
            .accessibilityIdentifier("diagram.fitToViewButton")
            Button {
                showSidebar.toggle()
            } label: {
                Label(.app("View.PackageDiagramView.Sidebar"), systemImage: "sidebar.trailing")
            }
            .help(.app("View.PackageDiagramView.ToggleSidebar"))
            .accessibilityIdentifier("diagram.sidebarToggleButton")
        }
    }

    private var canvasActions: LayoutBackedCanvasActions<PackageDiagramViewModel> {
        LayoutBackedCanvasActions(
            browser: model, diagram: diagram, model: viewModel,
            scale: $canvasScale, offset: $canvasOffset, viewportSize: $canvasViewportSize
        )
    }
}
