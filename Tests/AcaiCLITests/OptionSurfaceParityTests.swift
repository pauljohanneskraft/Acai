import ArgumentParser
import Foundation
import MCP
import Testing
@testable import AcaiCLI
@testable import AcaiMCP

/// A CLI command and the MCP tool that mirrors it have to spell the same concept the same way, so a
/// flag added to one can't silently go missing from the other. The table below is the whole contract:
/// a new flag either maps onto a tool argument or is declared here as one surface's own.
@Suite("Option surface parity", .timeLimit(.minutes(1)))
struct OptionSurfaceParityTests {

    /// One command and its 1:1 tool, plus what each surface keeps to itself.
    private struct SurfacePair {
        let command: String
        let tool: String
        /// Flags whose job a single tool argument does instead, mapped to that argument.
        var folded: [String: String] = [:]
        /// Flags the tool deliberately doesn't take, beyond the ones no tool takes.
        var cliOnly: Set<String> = []
        /// Arguments with no flag behind them — a positional, or something only a server needs.
        var toolOnly: Set<String> = []
    }

    /// `--format` and `--output` have no tool twin where a tool answers in the response itself;
    /// `--version` is the root's; the rest are process-shaped things a server never does.
    private let flagsNoToolTakes: Set<String> = [
        "--version", "--format", "--output", "--cache", "--no-fail", "--pretty"
    ]

    /// Every tool reuses one parse per path, which no command has to be told.
    private let argumentsEveryToolAdds: Set<String> = ["refresh"]

    private let diagramShapeFolding = [
        "--package": "kind", "--module-coupling": "kind", "--call-graph": "kind",
        "--call-graph-scope": "scope"
    ]

    private var pairs: [SurfacePair] {
        var pairs = [
            SurfacePair(command: "analyze", tool: "acai_analyze"),
            SurfacePair(command: "metrics", tool: "acai_metrics", cliOnly: ["--sort"]),
            SurfacePair(command: "quality", tool: "acai_quality"),
            SurfacePair(command: "callgraph", tool: "acai_callgraph"),
            SurfacePair(command: "inspect", tool: "acai_inspect"),
            SurfacePair(command: "dependents", tool: "acai_dependents", toolOnly: ["type"]),
            SurfacePair(
                command: "diff", tool: "acai_diff",
                cliOnly: [
                    "--diagram", "--notation", "--sequence-from", "--max-depth", "--state-from",
                    "--max-states", "--package", "--module-coupling", "--call-graph", "--call-graph-scope"
                ]),
            SurfacePair(
                command: "diagram", tool: "acai_diagram", folded: diagramShapeFolding,
                cliOnly: [
                    "--config", "--theme", "--direction", "--group-by", "--show-members",
                    "--no-show-members", "--min-access", "--show-external-types",
                    "--no-infer-composition", "--no-infer-dependency", "--color-by", "--rules",
                    "--focus-direction", "--focus-relationship", "--no-focus-interconnections"
                ])
        ]
        #if os(macOS)
        pairs += [
            SurfacePair(
                command: "image", tool: "acai_image", folded: diagramShapeFolding,
                cliOnly: [
                    "--source-old", "--from-old", "--grouping", "--min-access", "--hide-members",
                    "--focus-direction", "--focus-relationship", "--no-focus-interconnections"
                ]),
            SurfacePair(command: "atlas", tool: "acai_atlas"),
            SurfacePair(command: "hotspots", tool: "acai_hotspots")
        ]
        #endif
        return pairs
    }

    /// `--from`/`--source` are one `path` on a server that always analyses a tree it is given, and
    /// `--language` repeats where `languages` is a list.
    private func argumentName(for flag: String, folded: [String: String]) -> String {
        if let folded = folded[flag] { return folded }
        switch flag {
        case "--from", "--source":
            return "path"
        case "--source-old", "--from-old":
            return "pathOld"
        case "--source-new":
            return "pathNew"
        case "--language":
            return "languages"
        default:
            let parts = flag.dropFirst(2).split(separator: "-").map(String.init)
            return (parts.first ?? "") + parts.dropFirst().map(\.capitalizedFirst).joined()
        }
    }

    private func flags(ofCommandNamed name: String) throws -> Set<String> {
        let screen = try #require(
            AcaiCommand.configuration.subcommands
                .map { AcaiCommand.helpMessage(for: $0, columns: 200) }
                .first { $0.contains("USAGE: acai \(name) ") || $0.contains("USAGE: acai \(name)\n") },
            Comment(rawValue: "no `\(name)` subcommand"))
        let options = screen.components(separatedBy: "\nOPTIONS:\n").last ?? ""
        return Set(
            options.split(separator: "\n")
                .filter { $0.hasPrefix("  --") }
                .compactMap { $0.dropFirst(2).split(separator: " ").first }
                .map { String($0).trimmingCharacters(in: [","]) })
    }

    private func arguments(ofToolNamed name: String) throws -> Set<String> {
        let tool = try #require(
            ToolRegistry.standard.tools.first { $0.name == name }, Comment(rawValue: "no `\(name)` tool"))
        let properties = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue)
        return Set(properties.keys)
    }

    @Test("Every flag reaches its tool, or is declared as the CLI's own")
    func everyFlagReachesItsTool() throws {
        for pair in pairs {
            let arguments = try arguments(ofToolNamed: pair.tool)
            let missing = try flags(ofCommandNamed: pair.command)
                .filter { !flagsNoToolTakes.contains($0) && !$0.hasPrefix("--fail-on-") }
                .filter { !pair.cliOnly.contains($0) }
                .filter { !arguments.contains(argumentName(for: $0, folded: pair.folded)) }
                .sorted()
            #expect(
                missing.isEmpty,
                Comment(
                    rawValue: "`acai \(pair.command)` declares \(missing), which \(pair.tool) does not "
                        + "accept. Add the argument, or declare the flag in this pair's cliOnly."))
        }
    }

    @Test("Every tool argument has a flag behind it, or is declared as the tool's own")
    func everyToolArgumentHasAFlag() throws {
        for pair in pairs {
            let flags = try flags(ofCommandNamed: pair.command)
            let mapped = Set(flags.map { argumentName(for: $0, folded: pair.folded) })
            let unmatched = try arguments(ofToolNamed: pair.tool)
                .filter { !mapped.contains($0) }
                .filter { !argumentsEveryToolAdds.contains($0) && !pair.toolOnly.contains($0) }
                .sorted()
            #expect(
                unmatched.isEmpty,
                Comment(
                    rawValue: "\(pair.tool) accepts \(unmatched), which `acai \(pair.command)` has no "
                        + "flag for. Add the flag, or declare the argument in this pair's toolOnly."))
        }
    }

    /// Guards the sweeps: a table that named nothing would pass both vacuously.
    @Test("Every tool is paired with a command")
    func everyToolIsPaired() {
        let paired = Set(pairs.map(\.tool))
        let unpaired = ToolRegistry.standard.tools.map(\.name).filter { !paired.contains($0) }.sorted()
        #expect(unpaired.isEmpty, Comment(rawValue: "unpaired tool(s): \(unpaired)"))
    }
}

private extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
