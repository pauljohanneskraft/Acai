import AcaiCore

struct MetricsTextReport {
    let metrics: CodeMetrics
    let sort: MetricsSortKey
    let top: Int?

    func render() -> String {
        ([summary(), "", moduleTable(), "", typeTable(), "", smellTable()]).joined(separator: "\n")
    }

    private func summary() -> String {
        let c = metrics.counts
        let publicMembers = metrics.modules.reduce(0) { $0 + $1.publicMemberCount }
        return "Types: \(c.totalTypes)  Protocols: \(c.protocols)  Methods: \(c.methods)  "
            + "Properties: \(c.properties)  Relationships: \(c.relationships)  Public API: \(publicMembers)  "
            + "Lines: \(c.linesOfCode)"
    }

    private func moduleTable() -> String {
        let header = "MODULE".paddedTrailing(to: 18) + "types".paddedLeading(to: 6)
            + "I".paddedLeading(to: 7) + "A".paddedLeading(to: 7) + "D".paddedLeading(to: 7)
            + "  Ca".paddedLeading(to: 6) + "  Ce".paddedLeading(to: 6) + "loc".paddedLeading(to: 8)
        let rows = metrics.modules
            .sorted { $0.distanceFromMainSequence > $1.distanceFromMainSequence }
            .map { module in
                module.name.paddedTrailing(to: 18)
                    + String(module.typeCount).paddedLeading(to: 6)
                    + ratio(module.instability).paddedLeading(to: 7)
                    + ratio(module.abstractness).paddedLeading(to: 7)
                    + ratio(module.distanceFromMainSequence).paddedLeading(to: 7)
                    + String(module.afferentCoupling).paddedLeading(to: 6)
                    + String(module.efferentCoupling).paddedLeading(to: 6)
                    + String(module.linesOfCode).paddedLeading(to: 8)
            }
        return (["Modules (by distance from main sequence):", header] + rows).joined(separator: "\n")
    }

    private var rankedTypes: [CodeMetrics.TypeMetric] {
        metrics.rankedTypes(by: sort, top: top)
    }

    /// Classic OO metrics per type: fan-out/in, weighted methods (`wmc`), method count (`nom`), DIT, NOC.
    private func typeTable() -> String {
        let header = "TYPE".paddedTrailing(to: 34) + "MODULE".paddedTrailing(to: 16)
            + "out".paddedLeading(to: 5) + "in".paddedLeading(to: 5) + "wmc".paddedLeading(to: 5)
            + "nom".paddedLeading(to: 5) + "dit".paddedLeading(to: 5) + "noc".paddedLeading(to: 5)
            + "loc".paddedLeading(to: 7)
        let limited = rankedTypes
        let rows = limited.map { metric in
            metric.name.paddedTrailing(to: 34) + metric.module.paddedTrailing(to: 16)
                + String(metric.fanOut).paddedLeading(to: 5) + String(metric.fanIn).paddedLeading(to: 5)
                + String(metric.weightedMethods).paddedLeading(to: 5)
                + String(metric.numberOfMethods).paddedLeading(to: 5)
                + String(metric.depthOfInheritance).paddedLeading(to: 5)
                + String(metric.numberOfChildren).paddedLeading(to: 5)
                + String(metric.linesOfCode).paddedLeading(to: 7)
        }
        return (["Types (by \(sort.rawValue), top \(limited.count)):", header] + rows).joined(separator: "\n")
    }

    /// Code-smell metrics per type, kept in a second table so neither exceeds the 120-column budget.
    private func smellTable() -> String {
        let header = "TYPE".paddedTrailing(to: 34) + "MODULE".paddedTrailing(to: 16)
            + "rfc".paddedLeading(to: 5) + "pub".paddedLeading(to: 5) + "pub%".paddedLeading(to: 6)
            + "mut".paddedLeading(to: 5) + "par".paddedLeading(to: 5) + "data".paddedLeading(to: 6)
            + "nest".paddedLeading(to: 5) + "ovr".paddedLeading(to: 5) + "lcom".paddedLeading(to: 5)
            + "envy".paddedLeading(to: 5)
        let limited = rankedTypes
        let rows = limited.map { metric in
            metric.name.paddedTrailing(to: 34) + metric.module.paddedTrailing(to: 16)
                + String(metric.responseForClass).paddedLeading(to: 5)
                + String(metric.publicMemberCount).paddedLeading(to: 5)
                + percent(metric.publicMemberRatio).paddedLeading(to: 6)
                + String(metric.mutablePublicState).paddedLeading(to: 5)
                + String(metric.maxParameters).paddedLeading(to: 5)
                + percent(metric.dataClassScore).paddedLeading(to: 6)
                + String(metric.nestingDepth).paddedLeading(to: 5)
                + String(metric.overrideCount).paddedLeading(to: 5)
                + String(metric.lackOfCohesion).paddedLeading(to: 5)
                + String(metric.featureEnvyMethods).paddedLeading(to: 5)
        }
        return (["Code smells (by \(sort.rawValue), top \(limited.count)):", header] + rows).joined(separator: "\n")
    }

    private func ratio(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }
}
