import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

/// `--include-generated` is spelled once and accepted by every command that analyses a source tree,
/// `diagram`, `image`, `atlas` and `quality` among them. Dart is the fixture language because its
/// `LanguageConfiguration` carries a `generatedCodeFilter` (`.g.dart`); Swift's does not.
@Suite("Generated scope surface", .timeLimit(.minutes(2)))
struct GeneratedScopeSurfaceTests {

    private let analysingCommands = [
        "analyze", "diagram", "metrics", "quality", "inspect", "callgraph", "dependents", "diff"
    ]

    private func writeDartSource(in directory: URL) throws {
        try "class Model {\n  void run() {}\n}\n".write(
            to: directory.appendingPathComponent("model.dart"), atomically: true, encoding: .utf8)
        try "class GeneratedModel {\n  void run() {}\n}\n".write(
            to: directory.appendingPathComponent("model.g.dart"), atomically: true, encoding: .utf8)
    }

    /// `commandName` is nil for a subcommand that takes its name from its type, so the name comes
    /// from the generated help's USAGE line, as `CLIDocumentationCoverageTests` reads it.
    private func help(forCommandNamed name: String) -> String? {
        AcaiCommand.configuration.subcommands
            .map { AcaiCommand.helpMessage(for: $0, columns: 200) }
            .first { $0.contains("USAGE: acai \(name) ") || $0.contains("USAGE: acai \(name)\n") }
    }

    @Test("Every command that analyses a source tree declares --include-generated")
    func everyAnalysingCommandDeclaresTheFlag() throws {
        for name in analysingCommands {
            let screen = try #require(help(forCommandNamed: name), Comment(rawValue: "no `\(name)` subcommand"))
            #expect(
                screen.contains("--include-generated"),
                Comment(rawValue: "`acai \(name) --help` does not declare --include-generated."))
        }
    }

    @Test("diagram drops generated types by default and keeps them with the flag")
    func diagramHonoursTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try writeDartSource(in: dir)
            let bare = dir.appendingPathComponent("bare.dot")
            var excluded = try CLITestSupport.parseDiagram(
                ["--source", dir.path, "--language", "dart", "--output", bare.path])
            try await excluded.run()
            #expect(!(try String(contentsOf: bare, encoding: .utf8)).contains("GeneratedModel"))

            let wide = dir.appendingPathComponent("wide.dot")
            var included = try CLITestSupport.parseDiagram(
                ["--source", dir.path, "--language", "dart", "--include-generated", "--output", wide.path])
            try await included.run()
            #expect((try String(contentsOf: wide, encoding: .utf8)).contains("GeneratedModel"))
        }
    }

    @Test("quality ORs the flag with a rules file that excludes generated types")
    func qualityFlagWidensTheRulesKey() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try writeDartSource(in: dir)
            let rules = dir.appendingPathComponent("quality.yml")
            try """
            includeGenerated: false
            budgets:
              - metric: numberOfMethods
                max: 0
            """.write(to: rules, atomically: true, encoding: .utf8)

            #expect(try await qualitySubjects(in: dir, rules: rules, flags: []) == ["root.Model"])
            #expect(
                try await qualitySubjects(in: dir, rules: rules, flags: ["--include-generated"])
                    == ["root.GeneratedModel", "root.Model"])
        }
    }

    private func qualitySubjects(in dir: URL, rules: URL, flags: [String]) async throws -> [String] {
        let output = dir.appendingPathComponent("quality-\(flags.count).json")
        var command = try CLITestSupport.parseQuality(
            ["--source", dir.path, "--language", "dart", "--rules", rules.path,
             "--format", "json", "--output", output.path] + flags)
        try? await command.run()
        let report = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: output)) as? [String: Any])
        let quality = try #require(report["quality"] as? [String: Any])
        let violations = try #require(quality["violations"] as? [[String: Any]])
        return violations.compactMap { $0["subject"] as? String }.sorted()
    }
}
