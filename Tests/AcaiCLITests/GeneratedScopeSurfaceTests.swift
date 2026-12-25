import ArgumentParser
import Foundation
import Testing
import AcaiTestSupport
import AcaiQuality
@testable import AcaiCLI

@Suite("Generated scope surface", .timeLimit(.minutes(2)))
struct GeneratedScopeSurfaceTests {

    private var analysingCommands: [String] {
        let portable = [
            "analyze", "diagram", "metrics", "quality", "inspect", "callgraph", "dependents", "diff", "rules"
        ]
        #if os(macOS)
        return portable + ["image", "atlas", "hotspots"]
        #else
        return portable
        #endif
    }

    /// `commandName` is nil for a subcommand named after its type, so the name comes from USAGE.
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
            try GeneratedDartFixture(directory: dir).write()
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
            try GeneratedDartFixture(directory: dir).write()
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

    @Test("rules seeds its budgets from the same types quality judges")
    func rulesHonoursTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            let excluded = try await starterRules(in: dir, flags: [])
            #expect(excluded.contains("metric: weightedMethods\n    max: 1\n"))
            #expect(!excluded.contains("includeGenerated"))

            let included = try await starterRules(in: dir, flags: ["--include-generated"])
            #expect(included.contains("metric: weightedMethods\n    max: 5\n"))
            #expect(try QualityRules.load(yaml: included).includeGenerated)
        }
    }

    private func starterRules(in dir: URL, flags: [String]) async throws -> String {
        let output = dir.appendingPathComponent("rules-\(flags.count).yml")
        var command = try CLITestSupport.parseRules(
            ["--source", dir.path, "--language", "dart", "--output", output.path] + flags)
        try await command.run()
        return try String(contentsOf: output, encoding: .utf8)
    }

    #if os(macOS)
    @Test("image draws generated types only with the flag")
    func imageHonoursTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            #expect(try await !imageExceedsOneNode(in: dir, flags: []))
            #expect(try await imageExceedsOneNode(in: dir, flags: ["--include-generated"]))
        }
    }

    private func imageExceedsOneNode(in dir: URL, flags: [String]) async throws -> Bool {
        var command = try CLITestSupport.parseImage(
            ["--source", dir.path, "--language", "dart", "--max-nodes", "1",
             "--output", dir.appendingPathComponent("image.png").path] + flags)
        do {
            try await command.run()
            return false
        } catch {
            return GeneratedDartFixture(directory: dir).breachesOneNodeLimit("\(error)")
        }
    }

    @Test("atlas draws generated types on every diagram page only with the flag")
    func atlasHonoursTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            #expect(try await atlasPagesOverOneNode(in: dir, flags: []).isEmpty)
            #expect(
                try await atlasPagesOverOneNode(in: dir, flags: ["--include-generated"])
                    == ["Call Graph", "Class Diagram"])
        }
    }

    private func atlasPagesOverOneNode(in dir: URL, flags: [String]) async throws -> [String] {
        let command = try CLITestSupport.parseAtlas(
            ["--source", dir.path, "--language", "dart", "--max-nodes", "1",
             "--output", dir.appendingPathComponent("atlas.pdf").path] + flags)
        let artifact = try await command.artifactSource.resolve()
        return await command.diagramPages(for: artifact, rules: try command.resolvedRules())
            .filter { GeneratedDartFixture(directory: dir).breachesOneNodeLimit($0.image.failureReason ?? "") }
            .map(\.name)
            .sorted()
    }

    @Test("hotspots ranks generated files only with the flag")
    func hotspotsHonoursTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).commitChurned()

            #expect(try await hotspotPaths(in: dir, flags: []).isEmpty)
            #expect(try await hotspotPaths(in: dir, flags: ["--include-generated"]) == ["model.g.dart"])
        }
    }

    private func hotspotPaths(in dir: URL, flags: [String]) async throws -> [String] {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("hotspots-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: output) }
        var command = try CLITestSupport.parseHotspots(
            ["--source", dir.path, "--language", "dart", "--format", "json", "--output", output.path] + flags)
        try await command.run()
        let report = try JSONSerialization.jsonObject(with: Data(contentsOf: output)) as? [String: Any]
        return (report?["hotspots"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
    }
    #endif
}
