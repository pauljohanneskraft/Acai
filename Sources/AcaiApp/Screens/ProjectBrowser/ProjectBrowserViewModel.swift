import Combine
import Foundation
import SwiftUI
import AcaiGit
import AcaiLibrary
import AcaiCore
import AcaiDiagram
import AcaiRender

@MainActor
final class ProjectBrowserViewModel: ObservableObject {
    let store: ProjectStore
    @Published var selection: Selection?
    /// While set, ⌫ belongs to the freeform canvas rather than to the sidebar's selection.
    @Published var canvasHasDeletableSelection = false
    @Published var pendingExport: PendingExport?

    enum Selection: Hashable {
        case project(UUID)
        case codebase(UUID)
        case generatedDiagram(UUID)
        case freeformDiagram(UUID)
        /// Identified by its credential-free remote URL.
        case repository(URL)
        case findings(UUID)
        /// Identified by codebase id — the inspection is scoped to one codebase's already-parsed
        /// artifact, the same way `TypeQuery` itself is.
        case inspect(UUID)
    }

    private(set) var pendingOpen: Task<Void, Never>?
    private(set) var pendingSelectionPrune: Task<Void, Never>?
    private(set) var selectionPruneRuns = 0
    var memoryPressurePurges = 0
    @Published var derivedCaches = DerivedCaches()
    var storeSubscriptions: Set<AnyCancellable> = []
    let analyzers: CodebaseAnalyzerProviding
    let comparisonSources: ComparisonArtifactSourcing
    let checkouts: LocalCheckoutInspecting

    /// Each window has its own view model over the one shared store, so a change made through
    /// another window (or a system action) re-renders this one and prunes what it no longer finds.
    init(
        store: ProjectStore,
        analyzers: CodebaseAnalyzerProviding = CodebaseAnalyzingResolver(),
        comparisonSources: ComparisonArtifactSourcing = ComparisonArtifactResolver(),
        checkouts: LocalCheckoutInspecting = GitCheckoutInspector()
    ) {
        self.store = store
        self.analyzers = analyzers
        self.comparisonSources = comparisonSources
        self.checkouts = checkouts
        store.objectWillChange
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.objectWillChange.send()
                    self?.scheduleSelectionPrune()
                }
            }
            .store(in: &storeSubscriptions)
        store.analysisInvalidations
            .sink { [weak self] codebaseID in
                MainActor.assumeIsolated { self?.dropAnalysis(codebaseID: codebaseID) }
            }
            .store(in: &storeSubscriptions)
        publishWidgetSnapshotsOnDebouncedSaves()
        store.memoryPressure
            .observe { [weak self] in self?.purgeCachesUnderMemoryPressure() }
            .store(in: &storeSubscriptions)
    }

    /// Selects an item created in this same turn. Selecting it alongside `persistChanges(to:)`'s animated
    /// sidebar insertion intermittently leaves the detail column on the previous screen.
    func open(_ newSelection: Selection) {
        pendingOpen = Task { @MainActor [weak self] in
            self?.selection = newSelection
        }
    }

    func persistChanges(to projectID: UUID) {
        store.saveProject(id: projectID)
        publishWidgetSnapshots()
        // `withAnimation` isn't cosmetic: without an active transaction, removing a row from the
        // sidebar's `List`/`DisclosureGroup` outline can leave stale "ghost" child rows behind until
        // an unrelated selection change forces a full reload.
        withAnimation(.outlineChange) {
            pruneDanglingSelection()
            objectWillChange.send()
        }
    }

    /// `objectWillChange` fires before the mutation lands.
    private func scheduleSelectionPrune() {
        pendingSelectionPrune?.cancel()
        pendingSelectionPrune = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self else { return }
            pendingSelectionPrune = nil
            selectionPruneRuns += 1
            withAnimation(.outlineChange) { pruneDanglingSelection() }
        }
    }

    /// Clears `selection` when it points at a project/codebase/diagram/repository that no longer
    /// exists (e.g. after a delete), so the detail pane falls back to the empty state instead of a
    /// dead-end "not found" message.
    private func pruneDanglingSelection() {
        guard let selection, !selectionStillExists(selection) else { return }
        self.selection = nil
    }

    private func selectionStillExists(_ selection: Selection) -> Bool {
        switch selection {
        case .project(let id):
            store.projects.contains { $0.id == id }
        case .codebase(let id):
            codebase(for: id) != nil
        case .generatedDiagram(let id):
            store.generatedDiagrams[id] != nil
        case .freeformDiagram(let id):
            store.freeformDiagrams[id] != nil
        case .repository(let remoteURL):
            repositoryIndex().contains { $0.remoteURL == remoteURL }
        case .findings(let projectID):
            store.projects.contains { $0.id == projectID }
        case .inspect(let id):
            codebase(for: id) != nil
        }
    }

    // MARK: - Project / Codebase lifecycle

    var editing: ProjectCodebaseEditor {
        ProjectCodebaseEditor(
            store: store,
            persist: { [weak self] in self?.persistChanges(to: $0) },
            notify: { [weak self] in self?.objectWillChange.send() },
            invalidateAnalysis: { [weak self] id in self?.invalidateAnalysis(codebaseID: id) },
            analyzers: analyzers
        )
    }

    // MARK: - Generated Diagram CRUD

    var diagrams: GeneratedDiagramEditor {
        GeneratedDiagramEditor(
            store: store,
            persist: { [weak self] in self?.persistChanges(to: $0) },
            notify: { [weak self] in self?.objectWillChange.send() }
        )
    }

    // MARK: - Delta comparison (git revision) — state; behavior in +Comparison.swift

    /// Cached artifacts for delta mode, **semantic** (un-flattened, matching `semanticArtifact(for:)`
    /// — flattening happens at read, in `displayArtifact(for:)`), keyed by codebase directory +
    /// resolved git ref. Populated asynchronously by `ensureComparisonLoaded`.
    var comparisonArtifacts: [ComparisonKey: CodeArtifact] {
        get { derivedCaches.comparisonArtifacts }
        set { derivedCaches.comparisonArtifacts = newValue }
    }
    /// Flattened, display-ready derivation of `comparisonArtifacts`, filled lazily on read — mirrors
    /// `displayArtifactCache`'s "not `@Published`, pure derivation" reasoning below.
    var comparisonDisplayCache: [ComparisonKey: CodeArtifact] = [:]
    /// Resolved merge-base SHAs for pull-request comparisons, populated by `ensureComparisonLoaded`.
    var resolvedMergeBases: [MergeBaseKey: String] {
        get { derivedCaches.resolvedMergeBases }
        set { derivedCaches.resolvedMergeBases = newValue }
    }

    /// Most recent comparison load error, surfaced near the picker.
    @Published var comparisonError: String?
    /// Set with `comparisonError` when the comparison needs history a shallow clone doesn't have.
    @Published var comparisonNeedsFullHistory = false

    /// Files the user has checked off in a diagram's Compare panel changed-files list, and findings
    /// they've checked off in its "New findings" list — an in-memory, per-session reading aid, never
    /// persisted, keyed by diagram id. Reset by `updateComparisonGitRef`/`selectComparisonPullRequest`.
    @Published var comparisonReviewedFiles: [UUID: Set<String>] = [:]
    @Published var comparisonReviewedFindings: [UUID: Set<String>] = [:]

    /// Cached quality/dead-code/health analysis of `comparisonSemanticArtifact(for:)`, for the
    /// Compare panel's findings delta. Populated asynchronously by `ensureComparisonAnalysisLoaded`.
    var comparisonAnalyses: [ComparisonKey: CodebaseAnalysis] {
        get { derivedCaches.comparisonAnalyses }
        set { derivedCaches.comparisonAnalyses = newValue }
    }

    /// Memoised diagram-ready (flattened) form of each codebase's stored semantic artifact, keyed by
    /// codebase and stamped with its `lastIndexed` so a reindex invalidates it. Not `@Published`: it
    /// is a pure derivation of the stored artifact filled lazily on read (often during a view update),
    /// so mutating it must not trigger `objectWillChange`.
    var displayArtifactCache: [UUID: (stamp: Date?, artifact: CodeArtifact)] = [:]
    /// Not `@Published`: recorded on read, including during a view update. Four is two PR comparisons.
    var comparisonRecency = RecencyOrder<ComparisonKey>(capacity: 4)
    var mergeBaseRecency = RecencyOrder<MergeBaseKey>(capacity: 32)

    func generatedDiagram(for diagramID: UUID) -> GeneratedDiagram? {
        store.generatedDiagrams[diagramID]
    }

    // MARK: - Codebase analysis (metrics + scans)

    /// Identity of a cached analysis: it stays valid until the codebase is reindexed (`lastIndexed`),
    /// its quality-check configuration changes, or it is explicitly invalidated (`revision`,
    /// bumped for an in-place managed-rules edit that keeps the same path). The detail view keys its
    /// `.task` on this, so any change re-triggers the background recompute.
    struct AnalysisToken: Equatable {
        let lastIndexed: Date?
        let configuration: QualityCheckConfiguration?
        let revision: Int
    }

    /// A codebase's analysis is either being computed in the background or ready. The token it was
    /// keyed on is kept so a stale entry (after a reindex during computation) is recomputed.
    enum AnalysisState {
        case computing(AnalysisToken)
        case ready(AnalysisToken, CodebaseAnalysis)
    }

    /// Cached per-codebase analyses, populated asynchronously by `ensureAnalysisLoaded`; read through
    /// `analysis(for:)`. In-memory only — recomputed on demand rather than persisted.
    private var analyses: [UUID: AnalysisState] {
        get { derivedCaches.analyses }
        set { derivedCaches.analyses = newValue }
    }
    /// Bumped by `invalidateAnalysis` to force a recompute when the token's other fields can't see the
    /// change (an in-place managed-rules edit keeps the same rules path and reindex date).
    private var analysisRevisions: [UUID: Int] = [:]

    func analysisToken(for codebaseID: UUID) -> AnalysisToken {
        let codebase = codebase(for: codebaseID)
        return AnalysisToken(
            lastIndexed: codebase?.lastIndexed,
            configuration: codebase?.qualityCheck,
            revision: analysisRevisions[codebaseID, default: 0])
    }

    func analysis(for codebaseID: UUID) -> CodebaseAnalysis? {
        if case .ready(_, let analysis) = analyses[codebaseID] { return analysis }
        return nil
    }

    /// Unlike `analysis(for:)`, `nil` while the cached result predates a reindex or configuration change.
    func currentAnalysis(for codebaseID: UUID) -> CodebaseAnalysis? {
        guard case .ready(let token, let analysis) = analyses[codebaseID], token == analysisToken(for: codebaseID)
        else { return nil }
        return analysis
    }

    /// Computes and caches a codebase's analysis on a background thread. A no-op when a matching
    /// (same token) result is already cached or in flight.
    func ensureAnalysisLoaded(codebaseID: UUID) async {
        guard let codebase = codebase(for: codebaseID) else { return }
        let token = analysisToken(for: codebaseID)
        switch analyses[codebaseID] {
        case .ready(let cached, _) where cached == token:
            return  // already current for this token
        case .computing(let cached) where cached == token:
            return  // already in flight for this token
        default:
            break
        }
        guard let artifact = semanticArtifact(for: codebaseID) else { return }
        analyses[codebaseID] = .computing(token)
        let configuration = codebase.qualityCheck
        let analysis = await Task.detached(priority: .userInitiated) {
            CodebaseAnalysis(artifact: artifact, configuration: configuration)
        }.value
        // A reindex / config edit / invalidation during the computation supersedes this result; the
        // view's `.task` will have re-fired for the new token.
        guard analysisToken(for: codebaseID) == token else { return }
        analyses[codebaseID] = .ready(token, analysis)
        publishWidgetSnapshots()
    }

    /// Drops a codebase's cached analysis in every window, forcing a recompute. Used when a change the
    /// token can't otherwise see (an in-place rules-file edit) invalidates the check.
    func invalidateAnalysis(codebaseID: UUID) {
        store.analysisInvalidations.send(codebaseID)
    }

    private func dropAnalysis(codebaseID: UUID) {
        analysisRevisions[codebaseID, default: 0] += 1
        analyses.removeValue(forKey: codebaseID)
    }

    // MARK: - Codebase freshness

    /// `nil` from `freshness(for:)` means not yet checked, or no fingerprint to compare against.
    enum CodebaseFreshness: Equatable {
        case fresh
        case stale
    }

    private struct FreshnessToken: Equatable {
        let lastIndexed: Date?
        let indexedFingerprint: CodeStateFingerprint?
    }

    private enum FreshnessState {
        case computing(FreshnessToken)
        /// Keeps when the check ran, so the widget never presents an old check as a new one.
        case ready(FreshnessToken, CodebaseFreshness, Date)
    }

    /// In-memory only — recomputed on demand rather than persisted.
    @Published private var freshnessStates: [UUID: FreshnessState] = [:]

    private func freshnessToken(for codebaseID: UUID) -> FreshnessToken {
        let codebase = codebase(for: codebaseID)
        return FreshnessToken(lastIndexed: codebase?.lastIndexed, indexedFingerprint: codebase?.indexedFingerprint)
    }

    func freshness(for codebaseID: UUID) -> CodebaseFreshness? {
        freshnessCheck(for: codebaseID)?.freshness
    }

    /// `nil` too while the last check predates a reindex.
    func freshnessCheck(for codebaseID: UUID) -> (freshness: CodebaseFreshness, checkedAt: Date)? {
        guard case .ready(let token, let freshness, let checkedAt) = freshnessStates[codebaseID],
              token == freshnessToken(for: codebaseID)
        else { return nil }
        return (freshness, checkedAt)
    }

    func showsStaleBanner(codebaseID: UUID) -> Bool {
        freshness(for: codebaseID) == .stale
    }

    /// No-op when a matching (same token) result is already cached or in flight.
    func ensureFreshnessLoaded(codebaseID: UUID) async {
        let token = freshnessToken(for: codebaseID)
        switch freshnessStates[codebaseID] {
        case .ready(let cached, _, _) where cached == token:
            return
        case .computing(let cached) where cached == token:
            return
        default:
            break
        }
        await refreshFreshness(codebaseID: codebaseID)
    }

    func refreshFreshness(codebaseID: UUID) async {
        guard let codebase = codebase(for: codebaseID), let indexedFingerprint = codebase.indexedFingerprint else {
            freshnessStates.removeValue(forKey: codebaseID)
            return
        }
        let token = freshnessToken(for: codebaseID)
        freshnessStates[codebaseID] = .computing(token)
        let access = ScopedResourceAccess(path: codebase.directoryPath, bookmark: codebase.securityScopedBookmark)
        let revision = codebase.pinnedRevision
        let current = await Task.detached(priority: .utility) {
            try? access.withResolvedURL { url in
                CodebaseFreshnessChecker(directoryPath: url.path, revision: revision).currentFingerprint()
            }
        }.value
        // The caller (a screen the user has already navigated away from) cancelled this: never
        // publish a result nobody's there to see, so a background disk walk can't jog other screens.
        guard !Task.isCancelled else { return }
        // A reindex during the computation supersedes this result.
        guard freshnessToken(for: codebaseID) == token else { return }
        freshnessStates[codebaseID] = .ready(token, current == indexedFingerprint ? .fresh : .stale, Date())
        publishWidgetSnapshots()
    }

    // MARK: - Freeform Diagram CRUD

    var freeforms: FreeformDiagramEditor {
        FreeformDiagramEditor(
            store: store,
            persist: { [weak self] in self?.persistChanges(to: $0) },
            notify: { [weak self] in self?.objectWillChange.send() }
        )
    }

    func freeformDiagram(for diagramID: UUID) -> FreeformDiagram? {
        store.freeformDiagrams[diagramID]
    }

    // MARK: - Helpers

    func projectID(for codebaseID: UUID) -> UUID? {
        store.projects.first { project in
            project.codebases.contains { $0.id == codebaseID }
        }?.id
    }

    func repositoryIndex() -> [RepositoryIndexEntry] {
        RepositoryIndex(projects: store.projects).entries()
    }

    func codebase(for codebaseID: UUID) -> Codebase? {
        for p in store.projects {
            if let c = p.codebases.first(where: { $0.id == codebaseID }) {
                return c
            }
        }
        return nil
    }

    /// The diagram-ready (flattened) artifact the detail view, diagram views and export render from:
    /// nested types are hoisted to the top level with qualified names, generated types filtered out.
    /// Memoised per codebase (stamped with `lastIndexed`) since it is read on every view update.
    func artifact(for codebaseID: UUID) -> CodeArtifact? {
        guard let semantic = store.artifact(for: codebaseID) else { return nil }
        let stamp = codebase(for: codebaseID)?.lastIndexed
        if let cached = displayArtifactCache[codebaseID], cached.stamp == stamp {
            return cached.artifact
        }
        let display = semantic.displayReady
        displayArtifactCache[codebaseID] = (stamp, display)
        return display
    }

    /// The **semantic** (un-flattened) artifact used for metrics and scans: nested types are
    /// preserved so nesting depth and other tree-shaped metrics are computed correctly. Returned
    /// unfiltered — `CodebaseAnalysis` applies generated-type filtering once, driven by the quality
    /// rules' `includeGenerated` (default: exclude), so the whole statistics pane stays
    /// consistent and matches the CLI/MCP.
    func semanticArtifact(for codebaseID: UUID) -> CodeArtifact? {
        store.artifact(for: codebaseID)
    }

    func generatedDiagramsForProject(_ projectID: UUID) -> [GeneratedDiagram] {
        guard let project = store.projects.first(where: { $0.id == projectID }) else { return [] }
        return project.generatedDiagramIDs.compactMap { store.generatedDiagrams[$0] }
    }

    func freeformDiagramsForProject(_ projectID: UUID) -> [FreeformDiagram] {
        guard let project = store.projects.first(where: { $0.id == projectID }) else { return [] }
        return project.freeformDiagramIDs.compactMap { store.freeformDiagrams[$0] }
    }
}
