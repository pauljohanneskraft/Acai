/// Which per-type metric a bounded metrics report is ranked by, so `--top` / `top` names the worst
/// offenders rather than an arbitrary slice.
public enum MetricsSortKey: String, CaseIterable, Sendable {
    case fanOut
    case fanIn
    case weightedMethods
    case numberOfMethods
    case depthOfInheritance
    case numberOfChildren
    case responseForClass
    case publicMemberCount
    case publicMemberRatio
    case mutablePublicState
    case maxParameters
    case meanParameters
    case dataClassScore
    case overrideCount
    case nestingDepth
    case deepAndWide
    case lackOfCohesion
    case featureEnvyMethods
    case linesOfCode

    // `Double` so ratio/mean/score metrics sort alongside integer ones. A lookup table keeps this
    // within the cyclomatic-complexity budget instead of a case-per-metric switch.
    public func value(of metric: CodeMetrics.TypeMetric) -> Double {
        Self.accessors[self]?(metric) ?? 0
    }

    private static let accessors: [MetricsSortKey: @Sendable (CodeMetrics.TypeMetric) -> Double] = [
        .fanOut: { Double($0.fanOut) },
        .fanIn: { Double($0.fanIn) },
        .weightedMethods: { Double($0.weightedMethods) },
        .numberOfMethods: { Double($0.numberOfMethods) },
        .depthOfInheritance: { Double($0.depthOfInheritance) },
        .numberOfChildren: { Double($0.numberOfChildren) },
        .responseForClass: { Double($0.responseForClass) },
        .publicMemberCount: { Double($0.publicMemberCount) },
        .publicMemberRatio: { $0.publicMemberRatio },
        .mutablePublicState: { Double($0.mutablePublicState) },
        .maxParameters: { Double($0.maxParameters) },
        .meanParameters: { $0.meanParameters },
        .dataClassScore: { $0.dataClassScore },
        .overrideCount: { Double($0.overrideCount) },
        .nestingDepth: { Double($0.nestingDepth) },
        .deepAndWide: { Double($0.deepAndWide) },
        .lackOfCohesion: { Double($0.lackOfCohesion) },
        .featureEnvyMethods: { Double($0.featureEnvyMethods) },
        .linesOfCode: { Double($0.linesOfCode) }
    ]
}

extension CodeMetrics {
    /// Types worst-first by `sort`, cut to `top` when given. Ties break on `id` so a bounded report
    /// is the same list every run.
    public func rankedTypes(by sort: MetricsSortKey, top: Int? = nil) -> [TypeMetric] {
        let ranked = types.sorted { lhs, rhs in
            let (left, right) = (sort.value(of: lhs), sort.value(of: rhs))
            return left == right ? lhs.id < rhs.id : left > right
        }
        guard let top else { return ranked }
        return Array(ranked.prefix(max(top, 0)))
    }

    /// The whole metric set with its types ranked and bounded, for a report that carries the other
    /// sections too. Unchanged when `top` is absent, so an unbounded report keeps the analysis order.
    public func boundedToTop(_ top: Int?, rankedBy sort: MetricsSortKey) -> CodeMetrics {
        guard top != nil else { return self }
        var bounded = self
        bounded.types = rankedTypes(by: sort, top: top)
        return bounded
    }
}
