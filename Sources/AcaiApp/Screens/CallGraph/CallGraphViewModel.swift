import Foundation
import SwiftUI
import AcaiCore
import AcaiDiagram
import AcaiDiff
import AcaiLibrary
import AcaiQuality
import AcaiRender

@MainActor
final class CallGraphViewModel: ObservableObject, LayoutBackedCanvas {
    private var artifact: CodeArtifact
    private let scope: CallGraphScope
    private var comparisonArtifact: CodeArtifact?

    @Published private(set) var graph: CallGraph {
        didSet {
            callCounts = CallGraphCallCounts(graph: graph)
            rotorPlanCache.invalidate()
            layoutStore.invalidate()
        }
    }
    private(set) var callCounts = CallGraphCallCounts(graph: CallGraph())
    @Published private(set) var filter: AcaiQuality.Selector?
    @Published private(set) var emptyReason: DiagramEmptyReason = .codebase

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
    let layoutStore: DiagramLayoutStore<CallGraphLayoutModel>

    private var diff: CallGraphDiff?
    private var configLookups: CallGraphConfigModel

    /// A draft of the scope in effect, reusing lookups derived once per analysis.
    var draftScope: CallGraphConfigModel {
        var draft = configLookups
        draft.scope = scope
        return draft
    }

    // MARK: - Init

    init(
        artifact: CodeArtifact, scope: CallGraphScope, filter: AcaiQuality.Selector? = nil,
        restoredPositions: [String: CGPoint] = [:], comparisonArtifact: CodeArtifact? = nil,
        layoutStore: DiagramLayoutStore<CallGraphLayoutModel> = DiagramLayoutStore()
    ) {
        self.artifact = artifact
        self.scope = scope
        self.layoutStore = layoutStore
        self.comparisonArtifact = comparisonArtifact
        self.configLookups = CallGraphConfigModel(artifact: artifact)
        self.filter = filter
        self.graph = CallGraph()
        self.positionOverrides = restoredPositions
        rebuild()
    }

    func applyFilter(_ newFilter: AcaiQuality.Selector?) {
        filter = newFilter
        rebuild()
    }

    /// Re-derives in place for a new comparison; dragged positions and undo history no longer apply.
    func updateComparison(artifact: CodeArtifact, comparison: CodeArtifact?) {
        self.artifact = artifact
        self.comparisonArtifact = comparison
        configLookups = CallGraphConfigModel(artifact: artifact)
        rebuild()
        positionOverrides = [:]
        selectedNodeIDs = []
        history.clear()
    }

    var isEmpty: Bool { graph.nodes.isEmpty }

    private func rebuild() {
        let built = build(scope: scope, filter: filter)
        graph = built.graph
        diff = built.diff
        emptyReason = resolvedEmptyReason()
    }

    private func build(
        scope: CallGraphScope, filter: AcaiQuality.Selector?
    ) -> (graph: CallGraph, diff: CallGraphDiff?) {
        let callGraphFilter = CallGraphFilter(artifact: artifact, filter: filter)
        let new = callGraphFilter.apply(to: CallGraphBuilder(scope: scope).build(from: artifact))
        guard let comparisonArtifact else { return (new, nil) }
        let old = callGraphFilter.apply(to: CallGraphBuilder(scope: scope).build(from: comparisonArtifact))
        let diff = CallGraphDiff(old: old, new: new)
        return (diff.union, diff)
    }

    private func resolvedEmptyReason() -> DiagramEmptyReason {
        guard graph.nodes.isEmpty else { return .codebase }
        let isScoped = scope != .wholeCodebase
        let isFiltered = filter != nil
        if isScoped, hasNodes(scope: .wholeCodebase, filter: filter) { return .scope }
        if isFiltered, hasNodes(scope: scope, filter: nil) { return .filter }
        if isScoped, isFiltered, hasNodes(scope: .wholeCodebase, filter: nil) { return .scopeAndFilter }
        return .codebase
    }

    private func hasNodes(scope: CallGraphScope, filter: AcaiQuality.Selector?) -> Bool {
        !build(scope: scope, filter: filter).graph.nodes.isEmpty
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

    var layout: CallGraphLayoutModel {
        layoutStore.layout {
            CallGraphLayoutModel(graph: graph, positionOverrides: positionOverrides)
        } repositioning: {
            $0.applying(positionOverrides: positionOverrides)
        }
    }

    // MARK: - LayoutBackedCanvas

    var allNodeIDs: [String] { layout.nodes.map(\.id) }

    func nodeFrame(_ id: String) -> CGRect? { layout.frame(for: id) }

    var defaultNodeSize: CGSize { CGSize(width: 120, height: 52) }

    // MARK: - Image Export

    func exportPNGData(scale: CGFloat = 2) throws -> Data {
        try CallGraphImageRenderer().renderPNG(
            callGraph: graph,
            positionOverrides: positionOverrides,
            context: RenderingContext(scale: scale)
        )
    }
}
