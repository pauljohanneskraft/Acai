import ArgumentParser
import Foundation
import AcaiCore
import AcaiDiagram
import AcaiDiff
import AcaiLibrary

extension AcaiCommand {
    struct Diff: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show the structural delta between two revisions of a codebase",
            discussion: """
            Compares an OLD and a NEW artifact and reports only what structurally changed — added/\
            removed types, added/removed/changed relationships, and notable metric movement.

            Each side is either a stored analysis name / .json path (positional), or a source \
            directory to analyze on the fly (--source-old / --source-new):

              acai diff main-baseline HEAD-analysis
              acai diff old.json new.json
              acai diff main-baseline --source-new ./
            """
        )

        @Argument(help: "Old side: a stored analysis name or a path to a .json file.")
        var old: String?

        @Argument(help: "New side: a stored analysis name or a path to a .json file.")
        var new: String?

        @Option(name: .long, help: "Analyze this source directory as the OLD side instead of a stored artifact.")
        var sourceOld: String?

        @Option(name: .long, help: "Analyze this source directory as the NEW side instead of a stored artifact.")
        var sourceNew: String?

        @Option(name: .long, help: ArgumentHelp(
            "Limit on-the-fly analysis to one or more languages (\(LanguageNameCatalog.standard.namesList))."
        ))
        var language: [LanguageOption] = []

        @OptionGroup var generatedScope: GeneratedScopeOption

        @Option(name: .long, help: "Report format: human (default) or json.")
        var format: ReportFormatOption = .human

        @OptionGroup var json: JSONFormattingOption

        @Flag(name: .long, help: ArgumentHelp(
            "Render a delta diagram with added/removed/changed elements colour-coded, instead of a"
            + " textual report. Defaults to a class diagram; combine with one of --sequence-from /"
            + " --state-from / --package / --module-coupling / --call-graph for the other diagram types."
        ))
        var diagram = false

        @Option(name: .long, help: ArgumentHelp(
            "Delta-diagram notation: dot, mermaid. If omitted, inferred from --output's extension"
            + " (.dot/.gv: dot; .mmd/.md/.mermaid: mermaid); mermaid for any other extension or stdout."
        ))
        var notation: NotationOption?

        @Option(name: .long, help: "Delta a sequence diagram traced from this entry point (\"Type.method\").")
        var sequenceFrom: String?

        @Option(name: .long, help: "Maximum sequence-diagram call-graph depth.")
        var maxDepth: Int = 5

        @Option(name: .long, help: "Delta a value-flow state diagram for this variable (\"Type.variable\").")
        var stateFrom: String?

        @Option(name: .long, help: "Maximum number of distinct states before the analysis fails.")
        var maxStates: Int = 20

        @Flag(name: .long, help: "Delta a package/module dependency diagram.")
        var package = false

        @Flag(name: .long, help: "Delta the module coupling view (Ca/Ce/I/A/D plus main-sequence zone).")
        var moduleCoupling = false

        @Flag(name: .long, help: "Delta a static call graph.")
        var callGraph = false

        @Option(name: .long, help: "Scope the call-graph delta (\"type:Name\" or \"module:Name\").")
        var callGraphScope: String?

        @Flag(name: .long, help: ArgumentHelp(
            "Exit non-zero when the two sides differ in anything the report lists, metric movement included."
            + " With --diagram the report still decides: a change only the diagram shows, such as a different call in a"
            + " method body, doesn't count."
        ))
        var failOnChanges = false

        @Option(name: .long, help: "Output file path. Prints to stdout if omitted.")
        var output: String?

        mutating func validate() throws {
            try side(ref: old, source: sourceOld).validate(named: "old")
            try side(ref: new, source: sourceNew).validate(named: "new")
            let modeFlags = [sequenceFrom != nil, stateFrom != nil, package, moduleCoupling, callGraph]
                .filter { $0 }.count
            if modeFlags > 1 {
                throw ValidationError(
                    "Specify only one of --sequence-from, --state-from, --package, --module-coupling,"
                    + " or --call-graph.")
            }
            if modeFlags > 0 && !diagram {
                throw ValidationError("A diagram-type flag requires --diagram.")
            }
            if notation != nil && !diagram {
                throw ValidationError("--notation requires --diagram.")
            }
            if callGraphScope != nil && !callGraph {
                throw ValidationError("--call-graph-scope requires --call-graph.")
            }
            try DiagramLimits().validate(maxDepth: maxDepth, maxStates: maxStates)
        }

        mutating func run() async throws {
            let (oldArtifact, newArtifact) = try await DiffSides(
                old: side(ref: old, source: sourceOld),
                new: side(ref: new, source: sourceNew)
            ).resolved()

            if diagram {
                let rendered = RenderedReport.text(try deltaDiagram(old: oldArtifact, new: newArtifact))
                try rendered.writeOutput(to: output, label: "diff")
                guard failOnChanges else { return }
                try failIfChanged(await structuralDiff(old: oldArtifact, new: newArtifact))
            } else {
                let diff = await structuralDiff(old: oldArtifact, new: newArtifact)
                let health = HealthCheck(artifact: oldArtifact).summary
                    .combined(with: HealthCheck(artifact: newArtifact).summary)
                try report(for: diff, health: health).writeOutput(to: output, label: "diff")
                try failIfChanged(diff)
            }
        }

        private func structuralDiff(old: CodeArtifact, new: CodeArtifact) async -> ArtifactDiff {
            async let oldRevision = DiffRevision(old)
            async let newRevision = DiffRevision(new)
            return await ArtifactDiffer().diff(old: oldRevision, new: newRevision)
        }

        private func failIfChanged(_ diff: ArtifactDiff) throws {
            if failOnChanges && !diff.isEmpty { throw ExitCode.failure }
        }

        private func side(ref: String?, source: String?) -> DiffSide {
            DiffSide(ref: ref, source: source, language: language, generated: generatedScope.scope)
        }

        private func report(for diff: ArtifactDiff, health: HealthCheck.Summary) -> RenderedReport {
            switch format {
            case .human:
                return .text(diff.humanReport())
            case .json:
                return json.report(DiffPayload(diff: diff, health: health))
            }
        }

        /// Renders the union of both revisions with added=green/removed=red/changed=amber.
        private func deltaDiagram(old: CodeArtifact, new: CodeArtifact) throws -> String {
            let diagramFormat = notation?.diagramFormat ?? DiagramFormat(inferredFromOutput: output)
            if let sequenceFrom {
                return try SequenceDeltaExporter(
                    request: SequenceDiagramRequest(entryPoint: sequenceFrom, maxDepth: maxDepth)
                ).render(old: old, new: new, format: diagramFormat)
            } else if let stateFrom {
                return try StateDeltaExporter(
                    request: StateDiagramRequest(variable: stateFrom, maxStates: maxStates)
                ).render(old: old, new: new, format: diagramFormat)
            } else if package {
                return PackageDeltaExporter().render(old: old, new: new, format: diagramFormat)
            } else if moduleCoupling {
                return ModuleCouplingDeltaExporter().render(old: old, new: new, format: diagramFormat)
            } else if callGraph {
                return try CallGraphDeltaExporter(
                    request: CallGraphRequest(scope: CallGraphScopeOption(raw: callGraphScope))
                ).render(old: old, new: new, format: diagramFormat)
            }
            return ClassDeltaExporter().render(old: old, new: new, format: diagramFormat)
        }
    }
}

/// `health` combines both sides (weaker-trust view) so a consumer of `acai diff --format json` can
/// tell whether the delta rests on a trustworthy parse without a separate `acai analyze --health` run
/// per side.
private struct DiffPayload: Encodable {
    var diff: ArtifactDiff
    var health: HealthCheck.Summary
}
