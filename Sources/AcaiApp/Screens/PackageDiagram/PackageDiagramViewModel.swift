import Foundation
import SwiftUI
import AcaiCore
import AcaiDiagram
import AcaiDiff
import AcaiLibrary
import AcaiRender
import AcaiQuality

/// Backs the movement-only package diagram view. The `PackageDiagram` is derived from
/// the (enriched) artifact, so it always tracks the code — unlike sequence/state there is no
/// entry-point/scope configuration to choose and no analysis failure to surface; only the
/// (optional) selector `filter` is user-configurable. The user may drag module nodes; those
/// positions are the only other editable, undoable state. Conforms to `CanvasInteraction` so it
/// reuses the shared canvas (pan/zoom, drag, marquee, undo/redo).
@MainActor
final class PackageDiagramViewModel: ObservableObject, LayoutBackedCanvas {
    private var artifact: CodeArtifact
    private var comparisonArtifact: CodeArtifact?

    @Published private(set) var diagram: PackageDiagram {
        didSet {
            rotorPlanCache.invalidate()
            layoutStore.invalidate()
        }
    }
    @Published private(set) var filter: AcaiQuality.Selector?
    @Published private(set) var emptyReason: DiagramEmptyReason = .codebase

    /// Per-module centre overrides, keyed by module id.
    @Published var positionOverrides: [String: CGPoint] = [:] {
        didSet {
            rotorPlanCache.invalidate()
            layoutStore.invalidatePositions()
        }
    }
    @Published var selectedNodeIDs: Set<String> = []
    @Published var isMultiSelectActive = false

    let history = DiagramHistoryManager<[String: CGPoint]>()
    let rotorPlanCache = DiagramRotorPlanCache()
    let layoutStore: DiagramLayoutStore<PackageLayoutModel>

    private var diff: PackageDiagramDiff?

    // MARK: - Init

    init(
        artifact: CodeArtifact, filter: AcaiQuality.Selector? = nil,
        restoredPositions: [String: CGPoint] = [:], comparisonArtifact: CodeArtifact? = nil,
        layoutStore: DiagramLayoutStore<PackageLayoutModel> = DiagramLayoutStore()
    ) {
        self.artifact = artifact
        self.layoutStore = layoutStore
        self.comparisonArtifact = comparisonArtifact
        self.filter = filter
        self.diagram = PackageDiagram()
        self.positionOverrides = restoredPositions
        rebuild()
    }

    /// Re-derives the diagram for a new filter, keeping node positions (filtering only removes
    /// nodes/edges, it never repositions a surviving one).
    func applyFilter(_ newFilter: AcaiQuality.Selector?) {
        filter = newFilter
        rebuild()
    }

    /// Re-derives in place for a new comparison; dragged positions and undo history no longer apply.
    func updateComparison(artifact: CodeArtifact, comparison: CodeArtifact?) {
        self.artifact = artifact
        self.comparisonArtifact = comparison
        rebuild()
        positionOverrides = [:]
        selectedNodeIDs = []
        history.clear()
    }

    var isEmpty: Bool { diagram.nodes.isEmpty }

    private func rebuild() {
        let built = build(filter: filter)
        diagram = built.diagram
        diff = built.diff
        emptyReason = resolvedEmptyReason()
    }

    private func build(filter: AcaiQuality.Selector?) -> (diagram: PackageDiagram, diff: PackageDiagramDiff?) {
        let new = PackageDiagramBuilder(filter: filter).build(
            from: artifact.enriched(using: artifact.standardLanguageResolver))
        guard let comparisonArtifact else { return (new, nil) }
        let old = PackageDiagramBuilder(filter: filter).build(
            from: comparisonArtifact.enriched(using: comparisonArtifact.standardLanguageResolver))
        let diff = PackageDiagramDiff(old: old, new: new)
        return (diff.union, diff)
    }

    private func resolvedEmptyReason() -> DiagramEmptyReason {
        guard diagram.nodes.isEmpty, filter != nil else { return .codebase }
        return build(filter: nil).diagram.nodes.isEmpty ? .codebase : .filter
    }

    var isDeltaMode: Bool { diff != nil }

    func nodeDeltaColor(id: String) -> Color? {
        guard let diff, let hex = diff.status(ofNode: id).deltaHex else { return nil }
        return Color(hex: hex)
    }

    func edgeDeltaColor(from: String, to: String) -> Color? {
        guard let diff, let hex = diff.status(ofEdgeFrom: from, to: to).deltaHex else { return nil }
        return Color(hex: hex)
    }

    func edgeDeltaStatus(from: String, to: String) -> DeltaStatus? {
        diff?.status(ofEdgeFrom: from, to: to)
    }

    /// Non-color complement to `nodeDeltaColor(id:)`, feeding the node's badge overlay. `nil` when
    /// unchanged or not in delta mode.
    func nodeDeltaStatus(id: String) -> DeltaStatus? {
        guard let diff else { return nil }
        let status = diff.status(ofNode: id)
        return status == .unchanged ? nil : status
    }

    // MARK: - Layout

    var layout: PackageLayoutModel {
        layoutStore.layout {
            PackageLayoutModel(diagram: diagram, positionOverrides: positionOverrides)
        } repositioning: {
            $0.applying(positionOverrides: positionOverrides)
        }
    }

    // MARK: - LayoutBackedCanvas

    var allNodeIDs: [String] { layout.nodes.map(\.id) }

    func nodeFrame(_ id: String) -> CGRect? { layout.frame(for: id) }

    var defaultNodeSize: CGSize { CGSize(width: 140, height: 72) }

    // MARK: - Image Export

    func exportPNGData(scale: CGFloat = 2) throws -> Data {
        try PackageImageRenderer().renderPNG(
            packageDiagram: diagram,
            positionOverrides: positionOverrides,
            context: RenderingContext(scale: scale)
        )
    }
}
