import Foundation
import AcaiCore

extension ProjectBrowserViewModel {
    /// Published as one value, so dropping entries from several caches is a single update.
    struct DerivedCaches {
        var comparisonArtifacts: [ComparisonKey: CodeArtifact] = [:]
        var resolvedMergeBases: [MergeBaseKey: String] = [:]
        var comparisonAnalyses: [ComparisonKey: CodebaseAnalysis] = [:]
        var analyses: [UUID: AnalysisState] = [:]

        var entryCount: Int {
            comparisonArtifacts.count + resolvedMergeBases.count + comparisonAnalyses.count + analyses.count
        }

        mutating func drop(snapshots: [ComparisonKey], mergeBases: [MergeBaseKey]) {
            for key in snapshots {
                comparisonArtifacts.removeValue(forKey: key)
                comparisonAnalyses.removeValue(forKey: key)
            }
            for key in mergeBases {
                resolvedMergeBases.removeValue(forKey: key)
            }
        }

        /// An in-flight analysis is kept: dropping its marker would only start a duplicate recompute.
        mutating func dropAnalyses(notIn displayed: Set<UUID>) {
            analyses = analyses.filter { entry in
                if case .computing = entry.value { return true }
                return displayed.contains(entry.key)
            }
        }
    }

    /// Publishes once, and not at all when there is nothing to drop.
    func dropDerivations(
        snapshots: [ComparisonKey], mergeBases: [MergeBaseKey], analysesNotIn displayed: Set<UUID>? = nil
    ) {
        snapshots.forEach { comparisonDisplayCache.removeValue(forKey: $0) }
        var remaining = derivedCaches
        remaining.drop(snapshots: snapshots, mergeBases: mergeBases)
        if let displayed { remaining.dropAnalyses(notIn: displayed) }
        guard remaining.entryCount != derivedCaches.entryCount else { return }
        derivedCaches = remaining
    }

    /// Keeps only what the current selection renders from; the rest reloads or re-derives on next access.
    func purgeCachesUnderMemoryPressure() {
        memoryPressurePurges += 1
        let displayed = displayedComparison
        let displayedCodebases = displayedCodebaseIDs
        displayArtifactCache = displayArtifactCache.filter { displayedCodebases.contains($0.key) }
        dropDerivations(
            snapshots: comparisonRecency.purge(retaining: displayed.snapshots),
            mergeBases: mergeBaseRecency.purge(retaining: displayed.mergeBases),
            analysesNotIn: displayedCodebases)
    }

    var displayedCodebaseIDs: Set<UUID> {
        switch selection {
        case .codebase(let id), .inspect(let id):
            return [id]
        case .generatedDiagram(let id):
            return Set(generatedDiagram(for: id).map { [$0.codebaseID] } ?? [])
        case .project(let id), .findings(let id):
            return Set(store.projects.first { $0.id == id }?.codebases.map(\.id) ?? [])
        case .freeformDiagram, .repository, .none:
            return []
        }
    }
}
