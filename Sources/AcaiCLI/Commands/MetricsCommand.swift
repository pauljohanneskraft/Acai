import ArgumentParser
import Foundation
import AcaiCore
import AcaiLibrary

extension MetricsSortKey: ExpressibleByArgument {}

extension AcaiCommand {
    struct Metrics: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Compute static-analysis metrics: counts, coupling and OO metrics per type and module"
        )

        @OptionGroup var artifactSource: ArtifactSource
        @OptionGroup var generatedScope: GeneratedScopeOption

        @Option(name: .long, help: "Report format: human (default) or json.")
        var format: ReportFormatOption = .human

        @OptionGroup var json: JSONFormattingOption

        @Option(name: .long, help: ArgumentHelp(
            "Per-type ranking, applied to the human tables and to --top: "
            + "fanOut (default), fanIn, weightedMethods, numberOfMethods, depthOfInheritance, "
            + "numberOfChildren, "
            + "responseForClass, publicMemberCount, publicMemberRatio, mutablePublicState, maxParameters, "
            + "meanParameters, dataClassScore, overrideCount, nestingDepth, deepAndWide, lackOfCohesion, "
            + "featureEnvyMethods, linesOfCode."))
        var sort: MetricsSortKey = .fanOut

        @Option(name: .long, help: ArgumentHelp(
            "Report only the top N types by --sort, in human and JSON output alike."))
        var top: Int?

        @Option(name: .long, help: "Output file path. Prints to stdout if omitted.")
        var output: String?

        mutating func validate() throws {
            try artifactSource.validate()
        }

        mutating func run() async throws {
            let artifact = try await generatedScope.applied(to: artifactSource.resolve())
            let metrics = artifact.computeMetrics()
            let rendered: RenderedReport
            switch format {
            case .json:
                let payload = MetricsPayload(
                    metrics: metrics.boundedToTop(top, rankedBy: sort),
                    health: HealthCheck(artifact: artifact).summary)
                rendered = json.report(payload)
            case .human:
                rendered = .text(MetricsTextReport(metrics: metrics, sort: sort, top: top).render() + "\n")
            }
            try rendered.writeOutput(to: output, label: "metrics")
        }
    }
}

/// `health` lets a consumer of `acai metrics --format json` tell whether the metrics rest on a
/// trustworthy parse without a separate `acai analyze --health` round trip.
private struct MetricsPayload: Encodable {
    var metrics: CodeMetrics
    var health: HealthCheck.Summary
}
