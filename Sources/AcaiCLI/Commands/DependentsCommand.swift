import ArgumentParser
import AcaiCore
import AcaiLibrary

extension AcaiCommand {
    struct Dependents: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show the transitive dependents (blast radius) of a type"
        )

        @OptionGroup var artifactSource: ArtifactSource
        @OptionGroup var generatedScope: GeneratedScopeOption

        @Argument(help: "The type to analyze (simple name, qualified name, or id).")
        var type: String

        @Option(name: .long, help: "Limit reverse reachability to this many hops. Unlimited if omitted.")
        var depth: Int?

        @Option(name: .long, help: "Report format: human (default) or json.")
        var format: ReportFormatOption = .human

        @OptionGroup var json: JSONFormattingOption

        @Option(name: .long, help: "Output file path. Prints to stdout if omitted.")
        var output: String?

        mutating func validate() throws {
            try artifactSource.validate()
        }

        mutating func run() async throws {
            let artifact = try await generatedScope.applied(to: artifactSource.resolve())
            let report = ImpactAnalysis(artifact: artifact, rootType: type, maxDepth: depth).report

            let rendered: RenderedReport
            switch format {
            case .json:
                let payload = DependentsPayload(
                    dependents: report, health: HealthCheck(artifact: artifact).summary)
                rendered = json.report(payload)
            case .human:
                rendered = .text(humanReport(report))
            }
            try rendered.writeOutput(to: output, label: "dependents")
        }

        private func humanReport(_ report: ImpactAnalysis.Report) -> String {
            guard report.found else { return "Type '\(report.root)' not found.\n" }
            var lines = ["\(report.root): \(report.blastRadius) transitive dependent(s)."]
            for dependent in report.dependents {
                lines.append("  \(dependent.qualifiedName)\(dependent.location.suffix)")
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }
}

/// `health` lets a consumer of `acai dependents --format json` tell whether the blast radius rests on a
/// trustworthy parse without a separate `acai analyze --health` round trip.
private struct DependentsPayload: Encodable {
    var dependents: ImpactAnalysis.Report
    var health: HealthCheck.Summary
}
