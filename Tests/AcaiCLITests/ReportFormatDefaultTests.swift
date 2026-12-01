import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

/// `--format` means one thing on every command that reports — `human` or `json`, defaulting to
/// `human` — while a diagram's notation is `--notation`. `analyze` is the one command whose default
/// output is neither: without `--health` it writes the artifact JSON, which is the `--from` input.
@Suite("Report format defaults", .timeLimit(.minutes(2)))
struct ReportFormatDefaultTests {

    private func parseDiff(_ arguments: [String]) throws -> AcaiCommand.Diff {
        let root = try AcaiCommand.parseAsRoot(["diff"] + arguments)
        return try #require(root as? AcaiCommand.Diff)
    }

    @Test func everyReportCommandDefaultsToHuman() throws {
        #expect(try CLITestSupport.parseAnalyze(["--from", "x.json"]).format == .human)
        #expect(try CLITestSupport.parseMetrics(["--from", "x.json"]).format == .human)
        #expect(try CLITestSupport.parseInspect(["--from", "x.json"]).format == .human)
        #expect(try CLITestSupport.parseCallGraph(["--from", "x.json"]).format == .human)
        #expect(try CLITestSupport.parseDependents(["T", "--from", "x.json"]).format == .human)
        #expect(try CLITestSupport.parseQuality(["--from", "x.json"]).format == .human)
        #expect(try parseDiff(["a", "b"]).format == .human)
    }

    @Test func metricsWithoutAFormatPrintsTheHumanTable() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("metrics.txt")
            var cmd = try CLITestSupport.parseMetrics(
                ["--source", dir.path, "--language", "swift", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.hasPrefix("Types:"))
            #expect(!contents.contains("\"metrics\""))
        }
    }

    /// The artifact is the `--from` input rather than a report, so the default has nothing to do with
    /// `--format`: only `--health` reads it.
    @Test func analyzeWithoutHealthWritesTheArtifactJSONWhateverTheFormat() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            for format in ["human", "json"] {
                let output = dir.appendingPathComponent("artifact-\(format).json")
                var cmd = try CLITestSupport.parseAnalyze(
                    ["--source", dir.path, "--language", "swift", "--format", format,
                     "--output", output.path])
                try await cmd.run()
                let contents = try String(contentsOf: output, encoding: .utf8)
                #expect(contents.contains("\"schemaVersion\""))
                #expect(contents.contains("\"metadata\""))
            }
        }
    }

    @Test func analyzeHealthWithoutAFormatPrintsTheHumanReport() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("health.txt")
            var cmd = try CLITestSupport.parseAnalyze(
                ["--source", dir.path, "--language", "swift", "--health", "--output", output.path])
            try await cmd.run()
            #expect((try String(contentsOf: output, encoding: .utf8)).hasPrefix("Parse health:"))
        }
    }
}
