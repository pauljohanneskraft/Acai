/// A trust/health report over an artifact's parse diagnostics: how much of the codebase parsed
/// cleanly, and where it didn't. A low score means the parser stumbled, so any audit built on this
/// artifact is correspondingly untrustworthy — surface it before interpreting cycles/metrics/dead-code.
public struct HealthCheck: Sendable {
    public struct Report: Codable, Equatable, Sendable {
        /// Heuristic trust score in `0...1` (1 = no diagnostics). Defined as
        /// `1 - min(1, diagnostics / max(1, types))`: one diagnostic per type drives it to 0.
        /// Only a kind whose ``ParseDiagnostic/Kind/lowersTrust`` is true is scored here.
        public var score: Double
        /// Name-resolution score in `0...1`, scored like ``score`` over the kinds whose
        /// ``ParseDiagnostic/Kind/lowersResolution`` is true: an edge may be missing, not the parse.
        public var resolutionScore: Double = 1
        public var typeCount: Int
        public var diagnosticCount: Int
        /// Diagnostic counts keyed by kind (`error`, `missing`, `unresolvedReference`).
        public var countsByKind: [String: Int]
        /// Every diagnostic, each carrying its `SourceLocation` for a precise jump target.
        public var diagnostics: [ParseDiagnostic]
        /// The scope the parse ran over, in discovery order; empty for a single file parsed directly.
        public var discoveredRoots: [CodeArtifact.DiscoveredRoot] = []

        /// No build system's manifest was recognised anywhere, so the file set is an extension match.
        public var isFallbackOnly: Bool {
            !discoveredRoots.isEmpty && discoveredRoots.allSatisfy(\.isFallback)
        }

        /// The diagnostics ``resolutionScore`` is built from, in ``diagnostics`` order.
        public var resolutionDiagnostics: [ParseDiagnostic] {
            diagnostics.filter(\.kind.lowersResolution)
        }
    }

    /// The compact form of ``Report`` other commands embed in their own output: the score and
    /// diagnostic breakdown, without the full per-diagnostic list `acai analyze --health` provides.
    public struct Summary: Codable, Equatable, Sendable {
        public var score: Double
        public var diagnosticCount: Int
        public var countsByKind: [String: Int]

        public init(score: Double, diagnosticCount: Int, countsByKind: [String: Int]) {
            self.score = score
            self.diagnosticCount = diagnosticCount
            self.countsByKind = countsByKind
        }
    }

    private struct Scores {
        var trust: Double
        var resolution: Double
        var typeCount: Int
        var countsByKind: [String: Int]
    }

    /// Below this score, a command consuming an artifact should surface that its analysis rests on an
    /// untrustworthy parse rather than staying silent about it.
    public static let trustThreshold: Double = 0.8

    private let artifact: CodeArtifact

    public init(artifact: CodeArtifact) {
        self.artifact = artifact
    }

    public var report: Report {
        let scores = scores
        return Report(
            score: scores.trust,
            resolutionScore: scores.resolution,
            typeCount: scores.typeCount,
            diagnosticCount: artifact.metadata.parseDiagnostics.count,
            countsByKind: scores.countsByKind,
            diagnostics: artifact.metadata.parseDiagnostics.sorted {
                ($0.location.filePath, $0.location.line) < ($1.location.filePath, $1.location.line)
            },
            discoveredRoots: artifact.metadata.discoveredRoots)
    }

    /// Reads ``scores`` directly, so an embedded summary pays for neither the diagnostic sort nor
    /// the discovered-root copy.
    public var summary: Summary {
        let scores = scores
        return Summary(
            score: scores.trust,
            diagnosticCount: artifact.metadata.parseDiagnostics.count,
            countsByKind: scores.countsByKind)
    }

    private var scores: Scores {
        let typeCount = artifact.flattened().count
        var countsByKind: [String: Int] = [:]
        var trustCount = 0
        var resolutionCount = 0
        for diagnostic in artifact.metadata.parseDiagnostics {
            countsByKind[diagnostic.kind.rawValue, default: 0] += 1
            if diagnostic.kind.lowersTrust { trustCount += 1 }
            if diagnostic.kind.lowersResolution { resolutionCount += 1 }
        }
        let denominator = Double(max(1, typeCount))
        return Scores(
            trust: 1 - min(1, Double(trustCount) / denominator),
            resolution: 1 - min(1, Double(resolutionCount) / denominator),
            typeCount: typeCount,
            countsByKind: countsByKind)
    }
}

extension HealthCheck.Summary {
    /// Combines two summaries (e.g. a diff's old and new sides) into the weaker-trust view: the lower
    /// score, and diagnostic counts summed kind-by-kind.
    public func combined(with other: Self) -> Self {
        var countsByKind = countsByKind
        for (kind, count) in other.countsByKind {
            countsByKind[kind, default: 0] += count
        }
        return Self(
            score: min(score, other.score),
            diagnosticCount: diagnosticCount + other.diagnosticCount,
            countsByKind: countsByKind)
    }
}
