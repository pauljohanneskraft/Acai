import SwiftUI
import AcaiCore
import AcaiDiagram
import AcaiDiff
import AcaiQuality
import AcaiRender
import UniformTypeIdentifiers

/// Movement-only view for a generated sequence diagram. Regenerates the diagram from its stored
/// entry-point configuration and lets the user slide participant lifelines horizontally; built on
/// the shared canvas layer (`PannableCanvas`, drag gesture, undo/redo) like the class view.
struct SequenceDiagramView: View {
    let diagram: GeneratedDiagram
    let artifact: CodeArtifact
    let codebase: Codebase
    let isComparePresented: Binding<Bool>
    let comparisonArtifact: CodeArtifact?

    @EnvironmentObject private var model: ProjectBrowserViewModel
    @Environment(\.comparisonIdentity) private var comparisonIdentity
    // Not `private`: `SequenceDiagramView+Canvas.swift`'s extension (kept in its own file only to
    // stay under this file's own type-body-length limit) needs to read/write these too.
    @StateObject var viewModel: SequenceDiagramViewModel

    @State var canvasScale: CGFloat
    @State var canvasOffset: CGPoint
    @State var dragStartPositions: [String: CGPoint] = [:]
    @State var activeDragCanvasLocation: CGPoint?
    @State var canvasAutoPanController = EdgeAutoPanController()
    @State var canvasViewportSize = CGSize(width: 900, height: 600)
    @State var showSidebar = false
    @State var sidebarTab: DiagramSidebarTab = .settings
    @Namespace var rotorNamespace

    init(
        diagram: GeneratedDiagram, artifact: CodeArtifact, codebase: Codebase,
        isComparePresented: Binding<Bool>, comparisonArtifact: CodeArtifact? = nil
    ) {
        self.diagram = diagram
        self.artifact = artifact
        self.codebase = codebase
        self.isComparePresented = isComparePresented
        self.comparisonArtifact = comparisonArtifact
        let config = diagram.sequenceConfiguration
            ?? SequenceDiagramConfiguration(entryTypeName: "", entryMethodName: "")
        self._viewModel = StateObject(wrappedValue: SequenceDiagramViewModel(
            artifact: artifact,
            configuration: config,
            restoredPositions: diagram.nodePositions.mapValues { CGPoint(x: $0.x, y: $0.y) },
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
        diagramContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .diagramInspector(isPresented: $showSidebar, title: Text(verbatim: diagram.name)) { sidebar }
    }

    /// The config-sheet fields fold into the Settings tab (live draft + Apply, not a modal);
    /// Save as Freeform/Export Image move here from the toolbar.
    private var sidebar: SequenceDiagramSidebar {
        SequenceDiagramSidebar(
            viewModel: viewModel, codebaseID: codebase.id, tab: $sidebarTab,
            onApply: { config in
                viewModel.applyConfiguration(config)
                model.diagrams.updateSequenceConfiguration(diagramID: diagram.id, configuration: config)
                canvasActions.fitToView()
            },
            onApplyFilter: applyFilter,
            onSaveAsFreeform: canvasActions.saveAsFreeform,
            onExportImage: canvasActions.exportImage
        )
    }

    private var diagramContent: some View {
        Group {
            if viewModel.isEmpty {
                emptyState
            } else {
                canvasContent
            }
        }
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
                Label(.app("View.SequenceDiagramView.FitView"), systemImage: "rectangle.dashed")
            }
            .help(.app("View.SequenceDiagramView.FitDiagramVisibleCanvas"))
            .keyboardShortcut(.fitToView)
            .accessibilityIdentifier("diagram.fitToViewButton")
            Button {
                showSidebar.toggle()
            } label: {
                Label(.app("View.SequenceDiagramView.Sidebar"), systemImage: "sidebar.trailing")
            }
            .help(.app("View.SequenceDiagramView.ToggleSidebar"))
            .accessibilityIdentifier("diagram.sidebarToggleButton")
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        DiagramEmptyScopeOverlay(reason: viewModel.emptyReason) {
            ContentUnavailableView {
                Label(.app("View.SequenceDiagramView.NoCallsCouldTraced"), systemImage: "arrow.triangle.branch")
            } description: {
                Text(.app("View.SequenceDiagramView.CallsAreFollowedThrough"))
            } actions: {
                Button {
                    sidebarTab = .settings
                    showSidebar = true
                } label: {
                    Label(.app("View.SequenceDiagramView.EditConfiguration"), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("diagram.emptyScope.editConfigurationButton")
            }
        } onUndo: {
            applyFilter(nil)
        }
    }

    private func applyFilter(_ filter: AcaiQuality.Selector?) {
        viewModel.applyFilter(filter)
        model.diagrams.updateSequenceFilter(diagramID: diagram.id, filter: filter)
    }

    // MARK: - Canvas actions

    var canvasActions: LayoutBackedCanvasActions<SequenceDiagramViewModel> {
        LayoutBackedCanvasActions(
            browser: model, diagram: diagram, model: viewModel,
            scale: $canvasScale, offset: $canvasOffset, viewportSize: $canvasViewportSize
        )
    }
}
