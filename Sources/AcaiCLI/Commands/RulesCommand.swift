import ArgumentParser
import Foundation
import AcaiQuality
import AcaiLibrary

extension AcaiCommand {
    struct Rules: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rules",
            abstract: "Generate a candidate quality.yml from the current graph",
            discussion: """
            Infers a draft rules file — the module-cycle invariant plus budgets seeded from the \
            current worst-case metrics — so adopting `acai quality` is "review and edit a draft" \
            rather than "author from a blank page". Review and tighten the thresholds before \
            committing.

              acai rules --source ./ --output quality.yml
            """
        )

        @OptionGroup var artifactSource: ArtifactSource
        @OptionGroup var generatedScope: GeneratedScopeOption

        @Option(name: .long, help: "Output file path. Prints to stdout if omitted.")
        var output: String?

        mutating func validate() throws {
            try artifactSource.validate()
        }

        mutating func run() async throws {
            let artifact = try await generatedScope.applied(to: artifactSource.resolve())
            let graph = GraphView(
                artifact: artifact,
                languageResolver: artifact.standardLanguageResolver)
            try StarterQualityRules(graph: graph, includeGenerated: generatedScope.includeGenerated).yaml
                .writeOutput(to: output, label: "rules")
        }
    }
}
