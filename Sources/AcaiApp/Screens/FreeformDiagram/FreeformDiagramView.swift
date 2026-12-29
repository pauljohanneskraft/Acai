import SwiftUI
import AcaiCore
import UniformTypeIdentifiers

@MainActor
struct FreeformDiagramView: View {
    let diagramID: UUID
    @EnvironmentObject private var browserModel: ProjectBrowserViewModel
    @StateObject var viewModel = FreeformDiagramViewModel()

    // Not `private`: `FreeformDiagramView+Placement.swift` (a same-type extension in another file)
    // reads these to compute the placement ghost position and the commit-tap's canvas point.
    @State var canvasScale: CGFloat = 1.0
    @State var canvasOffset: CGPoint = .zero
    @State var dragStartPositions: [String: CGPoint] = [:]
    @State var activeDragCanvasLocation: CGPoint?
    @State private var canvasAutoPanController = EdgeAutoPanController()
    @State var activeResizeState: DiagramResizeState?
    // Not `private`: `FreeformDiagramView+Canvas.swift`'s `canvasContextMenu` sets this too.
    @State var showDeleteConfirmation = false
    @State var cursorLocation: CGPoint = .zero
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var canvasViewportSize = CGSize(width: 900, height: 600)
    @State private var showCheckpoints = false
    @State var isEditingText = false

    enum SidebarTab { case catalog, inspector }
    @State var showSidebar = false
    @State var sidebarTab: SidebarTab = .catalog
    @Namespace var rotorNamespace
    // Not `private`: `FreeformDiagramView+Placement.swift` reads this via `isCompactWidth`.
    #if os(iOS)
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    #endif

    var body: some View {
        canvasArea
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #if !os(macOS)
            // Let the canvas draw full-bleed under the floating toolbar and past the home
            // indicator, like a native drawing/canvas app, instead of stopping at the safe area.
            .ignoresSafeArea()
            #endif
            .onGeometryChange(for: CGSize.self) { $0.size } action: { canvasViewportSize = $0 }
            .onAppear { viewModel.updateDynamicTypeSize(dynamicTypeSize) }
            .onChange(of: dynamicTypeSize) { _, newValue in viewModel.updateDynamicTypeSize(newValue) }
            .inspector(isPresented: $showSidebar) {
                sidebarContent
                    .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
            }
            .onChange(of: viewModel.pendingPlacement) { _, newValue in
                beginningPlacementClosesCompactSidebar(newValue)
            }
            .onChange(of: viewModel.noteAwaitingTextFocus) { _, noteID in
                if let noteID { showDetails(forNode: noteID) }
            }
            #if os(iOS)
            .safeAreaInset(edge: .bottom) {
                if horizontalSizeClass == .compact, viewModel.bottomBarMode == .place {
                    FreeformBottomToolbar(viewModel: viewModel)
                }
            }
            #endif
            .toolbar {
                ToolbarItemGroup {
                    UndoRedoToolbarButtons(model: viewModel, onChange: {})
                    #if !os(macOS)
                    MultiSelectToggleButton(model: viewModel)
                    #endif

                    Button {
                        centerDiagram()
                    } label: {
                        Label(.app("View.FreeformDiagramView.FitView"), systemImage: "rectangle.dashed")
                    }
                    .help(.app("View.FreeformDiagramView.FitDiagramVisibleCanvas"))
                    .keyboardShortcut(.fitToView)
                    .accessibilityIdentifier("diagram.fitToViewButton")

                    Button {
                        showCheckpoints = true
                    } label: {
                        Label(.app("View.FreeformDiagramView.Checkpoints"), systemImage: "clock.arrow.circlepath")
                    }
                    .help(.app("View.FreeformDiagramView.SaveRestoreNamedSnapshot"))
                    .accessibilityIdentifier("diagram.checkpointsButton")

                    Button(action: exportImage) {
                        Label(.app("View.FreeformDiagramView.ExportImage"), systemImage: "photo")
                    }
                    .help(.app("View.FreeformDiagramView.ExportDiagramImage"))
                    .accessibilityIdentifier("diagram.exportImageButton")

                    Button {
                        sidebarTab = .catalog
                        showSidebar.toggle()
                    } label: {
                        Label(.app("View.FreeformDiagramView.Sidebar"), systemImage: "sidebar.trailing")
                    }
                    .help(.app("View.FreeformDiagramView.ToggleNodeCatalogInspector"))
                    .accessibilityIdentifier("diagram.sidebarToggleButton")
                }
                #if os(iOS)
                if horizontalSizeClass == .compact {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Picker(.app("View.FreeformDiagramView.BottomBarMode"), selection: $viewModel.bottomBarMode) {
                            Label(.app("View.FreeformDiagramView.Select"), systemImage: "cursorarrow")
                                .tag(FreeformDiagramViewModel.BottomBarMode.select)
                            Label(.app("View.FreeformDiagramView.Place"), systemImage: "plus.square.on.square")
                                .tag(FreeformDiagramViewModel.BottomBarMode.place)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityIdentifier("diagram.bottomBar.modePicker")

                        Button {
                            viewModel.beginAddingNote()
                        } label: {
                            Label(
                                .app("View.FreeformDiagramView.AddNote"),
                                systemImage: FreeformDiagramNodeKind.note.systemImage
                            )
                        }
                        .accessibilityIdentifier("diagram.bottomBar.noteButton")

                        Spacer()

                        Button {
                            viewModel.applyLastUsedConnectionTool()
                        } label: {
                            Label(
                                .app("View.FreeformDiagramView.QuickAdd"),
                                systemImage: viewModel.lastUsedConnectionToolSystemImage
                            )
                        }
                        .disabled(!viewModel.canApplyLastUsedConnectionTool)
                        .accessibilityIdentifier("diagram.bottomBar.quickAddButton")
                    }
                }
                #endif
            }
            #if os(macOS)
            .navigationTitle(diagramName)
            #else
            // A large title would eat vertical space from the canvas for little benefit — the
            // back button already carries the project context, so the diagram screen goes titleless.
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .onAppear {
                viewModel.configure(diagramID: diagramID, browserModel: browserModel)
                if let diagram = browserModel.freeformDiagram(for: diagramID) {
                    if diagram.canvasScale > 0.01 {
                        canvasScale = CGFloat(diagram.canvasScale)
                        canvasOffset = CGPoint(x: diagram.canvasOffsetX, y: diagram.canvasOffsetY)
                    }
                }
            }
            .onChange(of: viewModel.hasDeletableSelection, initial: true) { _, hasSelection in
                browserModel.canvasHasDeletableSelection = hasSelection
            }
            .onDisappear {
                viewModel.saveCanvasState(scale: canvasScale, offset: canvasOffset)
                browserModel.canvasHasDeletableSelection = false
            }
            .background {
                // Hidden buttons to capture keyboard shortcuts (external keyboard on iPad/Mac). Touch
                // users reach the same actions via `canvasContextMenu`'s selection section below.
                Group {
                    Button("") { showDeleteConfirmation = true }
                        .keyboardShortcut(.deleteSelection)
                        .disabled(!viewModel.hasDeletableSelection)

                    Button("") { viewModel.clipboard.copySelection() }
                        .keyboardShortcut(.copy)

                    Button("") { viewModel.clipboard.cutSelection() }
                        .keyboardShortcut(.cut)

                    Button("") { viewModel.clipboard.paste() }
                        .keyboardShortcut(.paste)

                    Button("") { viewModel.selectAll() }
                        .keyboardShortcut(.selectAll)
                }
                .hidden()
            }
            .undoRedoKeyboardShortcuts(model: viewModel, enabled: !isEditingText, onChange: {})
            .alert(
                deleteAlertTitle,
                isPresented: $showDeleteConfirmation
            ) {
                Button(.app("View.FreeformDiagramView.Delete"), role: .destructive) {
                    viewModel.deleteSelection()
                }
                Button(.app("View.FreeformDiagramView.Cancel"), role: .cancel) {}
            } message: {
                Text(.app("View.FreeformDiagramView.CanUndoActionZ"))
            }
            .sheet(isPresented: $showCheckpoints) {
                FreeformDiagramCheckpointsView(viewModel: viewModel)
            }
    }

    /// Renders the current diagram (WYSIWYG, including manual placement) to PNG and writes it —
    /// on the same terms as a generated diagram's own "Export Image" action.
    private func exportImage() {
        browserModel.exportImage(named: diagramName, using: viewModel)
    }

    private var diagramName: String {
        browserModel.freeformDiagram(for: diagramID)?.name
            ?? String(localized: .app("View.FreeformDiagramView.FreeformDiagram"))
    }

    private var deleteAlertTitle: LocalizedStringResource {
        if viewModel.selectedEdgeID != nil && viewModel.selectedNodeIDs.isEmpty {
            return .app("View.FreeformDiagramView.DeleteRelationship")
        }
        return .app("View.FreeformDiagramView.DeleteNodes \(viewModel.selectedNodeIDs.count)")
    }

    // MARK: - Canvas

    private var canvasArea: some View {
        let sequenceLayout = viewModel.sequence.sequenceLayout
        let rotors = viewModel.rotorPlan
        return PannableCanvas(
            model: viewModel,
            scale: $canvasScale,
            offset: $canvasOffset,
            activeDragCanvasLocation: activeDragCanvasLocation,
            autoPanController: canvasAutoPanController,
            onBackgroundTap: handleBackgroundTap
        ) { viewport in
            ZStack {
                containerNodeLayer(in: viewport, rotors: rotors)
                sequenceLayer(sequenceLayout, rotors: rotors)
                regularNodeLayer(in: viewport, rotors: rotors)
                edgeLayer(in: viewport, rotors: rotors)
                resizeHandleLayer
            }
            // While a catalog placement is pending, nodes stop intercepting taps so *any* tap on the
            // canvas — background or over an existing node — reaches `handleBackgroundTap` and
            // commits the placement there, instead of selecting/dragging whatever's underneath.
            .allowsHitTesting(viewModel.pendingPlacement == nil)
        }
        .diagramRotors(rotors, in: rotorNamespace) { target in
            canvasOffset = CanvasCentering(viewport: canvasViewportSize, scale: canvasScale)
                .offset(revealing: target.frame, from: canvasOffset)
        }
        .onPreferenceChange(NodeSizePreferenceKey.self) { measurements in
            viewModel.updateMeasuredSizes(measurements.sizes)
        }
        .onContinuousHover { phase in
            if case let .active(location) = phase {
                cursorLocation = location
            }
        }
        #if !os(macOS)
        // No hover on touch, so `cursorLocation` would otherwise stay at its initial `.zero` —
        // track the long-press's own touch-down location instead, so the context menu's "add node"
        // inserts under the finger rather than at a fixed, stale point.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0).onChanged { value in
                cursorLocation = value.location
            }
        )
        #endif
        .contextMenu {
            canvasContextMenu
        }
        .onDrop(of: [.text], isTargeted: nil) { providers, location in
            handleCatalogDrop(providers: providers, screenLocation: location)
        }
        .overlay {
            if viewModel.nodes.isEmpty && viewModel.pendingPlacement == nil {
                emptyCanvasHint
            }
        }
        .overlay {
            placementGhostOverlay
        }
        .overlay(alignment: .topTrailing) {
            placementCancelButton
        }
        .background {
            // Hidden button so Escape (macOS, external keyboard on iPad) backs out of placement
            // mode — the explicit "or Escape key" cancel affordance alongside `placementCancelButton`.
            Button("") { viewModel.cancelPlacement() }
                .keyboardShortcut(.cancelPlacement)
                .hidden()
        }
    }

    private var emptyCanvasHint: some View {
        VStack(spacing: .spacingM) {
            Image(systemName: "hand.draw")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(.app("View.FreeformDiagramView.CanvasEmpty"))
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(localized: emptyCanvasHintText)
                .font(.callout)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .allowsHitTesting(false)
    }

    private var emptyCanvasHintText: LocalizedStringResource {
        #if os(macOS)
        .app("View.FreeformDiagramView.RightClickToAddNode")
        #else
        .app("View.FreeformDiagramView.TouchAndHoldToAddNode")
        #endif
    }

    // MARK: - Canvas Fit

    private func centerDiagram() {
        guard let fit = FitToView(
            nodeIDs: viewModel.allNodeIDs,
            rect: { viewModel.nodeRect($0) },
            viewport: canvasViewportSize
        ).transform else { return }
        canvasScale = fit.scale
        canvasOffset = fit.offset
        viewModel.saveCanvasState(scale: canvasScale, offset: canvasOffset)
    }

    // MARK: - Insertion Helpers

    // Not `private`: `FreeformDiagramView+Canvas.swift`'s `canvasContextMenu` calls this too.
    func insertNode(kind: FreeformDiagramNodeKind, at canvasPoint: CGPoint) {
        viewModel.addNode(kind: kind, name: kind.defaultNodeName, at: canvasPoint)
    }

    private func handleCatalogDrop(providers: [NSItemProvider], screenLocation: CGPoint) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let kindID = object as? String else { return }
            guard let kind = FreeformDiagramNodeKind.allCases.first(where: { $0.id == kindID }) else { return }
            Task { @MainActor in
                let canvasPoint = CGPoint(
                    x: (screenLocation.x - canvasOffset.x) / canvasScale,
                    y: (screenLocation.y - canvasOffset.y) / canvasScale
                )
                insertNode(kind: kind, at: canvasPoint)
            }
        }
        return true
    }
}
