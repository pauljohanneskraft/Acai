import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

/// `analyze` is the one command whose default output is neither: it writes the `--from` input.
@Suite("Report format defaults", .timeLimit(.minutes(2)))
struct ReportFormatDefaultTests {

    private func parseDiff(_ arguments: [String]) throws -> AcaiCommand.Diff {
        let root = try AcaiCommand.parseAsRoot(["diff"] + arguments)
        return try #require(root as? AcaiCommand.Diff)
    }

    @Test func everyReportCommandDefaultsToHuman() throws {
        #expect(try CLIRunner().parseAnalyze(["--from", "x.json"]).format == .human)
        #expect(try CLIRunner().parseMetrics(["--from", "x.json"]).format == .human)
        #expect(try CLIRunner().parseInspect(["--from", "x.json"]).format == .human)
        #expect(try CLIRunner().parseCallGraph(["--from", "x.json"]).format == .human)
        #expect(try CLIRunner().parseDependents(["T", "--from", "x.json"]).format == .human)
        #expect(try CLIRunner().parseQuality(["--from", "x.json"]).format == .human)
        #expect(try parseDiff(["a", "b"]).format == .human)
    }

    @Test func metricsWithoutAFormatPrintsTheHumanTable() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("metrics.txt")
            var cmd = try CLIRunner().parseMetrics(
                ["--source", dir.path, "--language", "swift", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.hasPrefix("Types:"))
            #expect(!contents.contains("\"metrics\""))
        }
    }

    /// The artifact is the `--from` input rather than a report, so only `--health` reads `--format`.
    @Test func analyzeWithoutHealthWritesTheArtifactJSONWhateverTheFormat() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            for format in ["human", "json"] {
                let output = dir.appendingPathComponent("artifact-\(format).json")
                var cmd = try CLIRunner().parseAnalyze(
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
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("health.txt")
            var cmd = try CLIRunner().parseAnalyze(
                ["--source", dir.path, "--language", "swift", "--health", "--output", output.path])
            try await cmd.run()
            #expect((try String(contentsOf: output, encoding: .utf8)).hasPrefix("Parse health:"))
        }
    }
}
