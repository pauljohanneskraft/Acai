import Charts
import SwiftUI
import AcaiCore

/// Read-only analysis view: every module plotted as a point on an Abstractness-vs-
/// Instability chart, with Robert Martin's main-sequence line (`A + I = 1`) drawn across it. Not a
/// movement canvas (no drag/undo/redo/Save-as-Freeform/Export — see `GeneratedDiagram+Freeform.swift`'s
/// doc comment on why) — this is a chart over metrics `ModuleCouplingChartLoader` computes off the
/// main actor, once per analysis identity.
///
/// Never encode meaning in color alone: each point's zone is additionally carried
/// by `Charts`' categorical `.symbol(by:)` (a distinct marker shape per zone) and restated as text
/// in the ranked legend list and in each point's accessibility value.
struct ModuleCouplingChartView: View {
    let diagram: GeneratedDiagram
    let codebase: Codebase
    private let artifact: CodeArtifact

    @EnvironmentObject private var model: ProjectBrowserViewModel
    @State private var loader = ModuleCouplingChartLoader()
    @State private var showSidebar = false
    @State private var reindexPhase: AsyncOperationPhase = .idle
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    init(diagram: GeneratedDiagram, artifact: CodeArtifact, codebase: Codebase) {
        self.diagram = diagram
        self.artifact = artifact
        self.codebase = codebase
    }

    private var chartIdentity: ModuleCouplingChartIdentity {
        ModuleCouplingChartIdentity(
            analysis: model.analysisToken(for: codebase.id),
            comparisonBaseRef: diagram.comparisonBaseRef,
            comparisonGitRef: diagram.comparisonGitRef,
            showsComparisonArtifact: model.comparisonNewArtifact(for: diagram) != nil)
    }

    private var metricsPhase: AsyncOperationPhase {
        guard loader.data != nil, !loader.isComputing else {
            return .loading(.app("View.ModuleCouplingChartView.ComputingMetrics"))
        }
        return .loaded
    }

    private var isCompactWidth: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        sidebarPresentedContent
            .navigationTitle(diagram.name)
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbarContent }
            .task(id: chartIdentity) { await loader.load(identity: chartIdentity, of: artifact) }
    }

    @ViewBuilder
    private var sidebarPresentedContent: some View {
        #if os(iOS)
        if isCompactWidth {
            chartContent
                .sheet(isPresented: $showSidebar) {
                    NavigationStack {
                        legendList
                            .navigationTitle(.app("View.ModuleCouplingChartView.Modules"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(.app("View.ModuleCouplingChartView.Done")) { showSidebar = false }
                                        .accessibilityIdentifier("diagram.sidebarDoneButton")
                                }
                            }
                    }
                }
        } else {
            chartContent
                .inspector(isPresented: $showSidebar) {
                    legendList.inspectorColumnWidth(min: 240, ideal: 300, max: 380)
                }
        }
        #else
        chartContent
            .inspector(isPresented: $showSidebar) {
                legendList.inspectorColumnWidth(min: 240, ideal: 300, max: 380)
            }
        #endif
    }

    // MARK: - Chart

    /// Outside the empty state, which a successful reindex replaces.
    private var chartContent: some View {
        VStack(spacing: .zero) {
            AsyncOperationStatusView(identifierPrefix: "moduleCoupling.metrics", phase: metricsPhase)
            AsyncOperationStatusView(identifierPrefix: "moduleCoupling.reindex", phase: reindexPhase)
            stateContent
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        if let data = loader.data {
            if let reason = data.emptyReason {
                emptyState(reason)
            } else {
                chart(data)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Reindexing unchanged paths would resolve the same modules, so only "no types" offers it.
    private func emptyState(_ reason: ModuleCouplingChartData.EmptyReason) -> some View {
        VStack(spacing: .spacingM) {
            Image(systemName: "chart.xyaxis.line").font(.system(size: 28)).foregroundStyle(.secondary)
            Text(localized: text(for: reason))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if reason == .noTypes {
                reindexButton
            }
        }
        .padding(.spacingXL)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moduleCoupling.emptyState")
    }

    private func text(for reason: ModuleCouplingChartData.EmptyReason) -> LocalizedStringResource {
        switch reason {
        case .noTypes:
            .app("View.ModuleCouplingChartView.NoTypesFound")
        case .noModuleLayout:
            .app("View.ModuleCouplingChartView.NoModuleLayout")
        case .singleModule(let name):
            .app("View.ModuleCouplingChartView.OnlyOneModule \(name)")
        }
    }

    private var reindexButton: some View {
        Button(action: reindex) {
            Label(.app("View.ModuleCouplingChartView.Reindex"), systemImage: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(reindexPhase.isInFlight)
        .accessibilityIdentifier("moduleCoupling.reindexButton")
        .contextMenu {
            Button(action: reindex) {
                Label(.app("View.ModuleCouplingChartView.Reindex"), systemImage: "arrow.clockwise")
            }
        }
    }

    private func reindex() {
        guard !reindexPhase.isInFlight else { return }
        reindexPhase = .loading(.app("View.ModuleCouplingChartView.Reindexing"))
        Task {
            let outcome = await model.editing.reindex(codebaseID: codebase.id)
            reindexPhase = AsyncOperationPhase(
                outcome, failure: .app("View.ModuleCouplingChartView.ReindexFailed"))
        }
    }

    private func chart(_ data: ModuleCouplingChartData) -> some View {
        Chart {
            ForEach(mainSequenceLine, id: \.self.instability) { point in
                LineMark(
                    x: .value(Text(.app("View.ModuleCouplingChartView.InstabilityAxis")), point.instability),
                    y: .value(Text(.app("View.ModuleCouplingChartView.AbstractnessAxis")), point.abstractness)
                )
                .foregroundStyle(.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .interpolationMethod(.linear)
            }
            ForEach(data.points) { point in
                modulePointMark(point)
            }
        }
        .chartXScale(domain: 0...1)
        .chartYScale(domain: 0...1)
        .chartXAxisLabel { Text(.app("View.ModuleCouplingChartView.InstabilityAxis")) }
        .chartYAxisLabel { Text(.app("View.ModuleCouplingChartView.AbstractnessAxis")) }
        .chartForegroundStyleScale([
            category(.painful): Color.red,
            category(.useless): Color.orange,
            category(.balanced): Color.green
        ])
        .chartSymbolScale([
            category(.painful): BasicChartSymbolShape.triangle,
            category(.useless): BasicChartSymbolShape.square,
            category(.balanced): BasicChartSymbolShape.circle
        ])
        .chartLegend(position: .bottom)
    }

    /// Split out of `chart`'s `ForEach` body — chaining every modifier inline made the containing
    /// expression too large for the type checker to solve in reasonable time.
    private func modulePointMark(_ point: ModuleCouplingChartData.Point) -> some ChartContent {
        let zone = point.zone.title
        let instability = percent(point.instability)
        let abstractness = percent(point.abstractness)
        let distance = percent(point.distance)
        let value: LocalizedStringResource =
            .app("View.ModuleCouplingChartView.PointValue \(zone) \(instability) \(abstractness) \(distance)")
        return PointMark(
            x: .value(Text(.app("View.ModuleCouplingChartView.InstabilityAxis")), point.instability),
            y: .value(Text(.app("View.ModuleCouplingChartView.AbstractnessAxis")), point.abstractness)
        )
        .symbol(by: .value(Text(.app("View.ModuleCouplingChartView.ZoneCategory")), category(point.zone)))
        .foregroundStyle(by: .value(Text(.app("View.ModuleCouplingChartView.ZoneCategory")), category(point.zone)))
        .symbolSize(symbolSize(for: point.distance))
        .accessibilityLabel(point.name)
        .accessibilityValue(Text(localized: value))
    }

    /// The legend shows the category itself, so it is the zone's localized name.
    private func category(_ zone: ModuleCouplingChartData.Zone) -> String {
        String(localized: zone.title)
    }

    /// Two endpoints are enough for `Charts` to draw the whole `A + I = 1` line.
    private var mainSequenceLine: [(instability: Double, abstractness: Double)] {
        [(0, 1), (1, 0)]
    }

    /// Bigger marker = farther from the main sequence — a second, size-based non-color signal
    /// alongside the shape/label ones.
    private func symbolSize(for distance: Double) -> Double {
        60 + distance * 140
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    // MARK: - Legend / sidebar

    private var legendList: some View {
        List(loader.data?.rankedByDistance ?? []) { point in
            VStack(alignment: .leading, spacing: .spacingXS) {
                HStack {
                    Image(systemName: point.zone.symbolName)
                    Text(verbatim: point.name).font(.callout.bold())
                    Spacer()
                    Text(verbatim: percent(point.distance)).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                let instability = percent(point.instability)
                let abstractness = percent(point.abstractness)
                Text(.app("View.ModuleCouplingChartView.Zone \(point.zone.title) \(instability) \(abstractness)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        #if os(macOS)
        .listStyle(.inset)
        #endif
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                showSidebar.toggle()
            } label: {
                Label(.app("View.ModuleCouplingChartView.Sidebar"), systemImage: "sidebar.trailing")
            }
            .help(.app("View.ModuleCouplingChartView.ToggleRankedModuleList"))
            .accessibilityIdentifier("diagram.sidebarToggleButton")
        }
    }
}
