import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

@Suite("Failure gates", .timeLimit(.minutes(1)))
struct FailureGateTests {

    private let original = "class Account {\n    func open(_ flag: Bool) {}\n}\n"

    /// Runs `acai` on one Swift source per name in `sources`; `{name}` in an argument is its directory.
    private func run(
        _ arguments: [String], sources: [String: String]
    ) async throws -> (exitCode: ExitCode, report: String) {
        try await CLITestSupport.withTempDirectory { dir in
            var arguments = arguments
            for (name, source) in sources {
                let side = dir.appendingPathComponent(name, isDirectory: true)
                try FileManager.default.createDirectory(at: side, withIntermediateDirectories: true)
                try source.write(to: side.appendingPathComponent("m.swift"), atomically: true, encoding: .utf8)
                arguments = arguments.map { $0 == "{\(name)}" ? side.path : $0 }
            }
            let output = dir.appendingPathComponent("report.txt")
            var exitCode = ExitCode.success
            do {
                let parsed = try AcaiCommand.parseAsRoot(arguments + ["--output", output.path])
                var command = try #require(parsed as? any AsyncParsableCommand)
                try await command.run()
            } catch {
                exitCode = CLITestSupport.exitCode(for: error)
            }
            return (exitCode, (try? String(contentsOf: output, encoding: .utf8)) ?? "")
        }
    }

    private func diff(_ flags: [String], from old: String, to new: String) async throws
        -> (exitCode: ExitCode, report: String) {
        try await run(
            ["diff", "--source-old", "{old}", "--source-new", "{new}"] + flags, sources: ["old": old, "new": new])
    }

    private func callGraph(_ flags: [String], of source: String) async throws
        -> (exitCode: ExitCode, report: String) {
        try await run(["callgraph", "--source", "{code}"] + flags, sources: ["code": source])
    }

    // MARK: - diff

    @Test(arguments: [[], ["--diagram"]])
    func changesFailADiffOnlyWithTheFlag(mode: [String]) async throws {
        let changed = original + "class Added {}\n"
        let gated = try await diff(mode + ["--fail-on-changes"], from: original, to: changed)
        #expect(gated.exitCode == .failure)
        #expect(gated.report.contains("Added"))
        #expect(try await diff(mode, from: original, to: changed).exitCode == .success)
    }

    @Test(arguments: [[], ["--diagram"]])
    func equalSidesPassTheGate(mode: [String]) async throws {
        #expect(try await diff(mode + ["--fail-on-changes"], from: original, to: original).exitCode == .success)
    }

    @Test func aMetricMovementAloneFailsTheGate() async throws {
        let unused = original + "class Ledger {}\n"
        let used = unused.replacingOccurrences(of: "{}\n}", with: "{ _ = Ledger() }\n}")
        let gated = try await diff(["--fail-on-changes"], from: unused, to: used)
        #expect(gated.report.hasPrefix("Type metric changes:"))
        #expect(gated.exitCode == .failure)
    }

    /// The package diagram of these two sides is the same.
    @Test func theDiagramGateCoversWhatTheDiagramLeavesOut() async throws {
        let renamed = original.replacingOccurrences(of: "open", with: "close")
        let flags = ["--diagram", "--package"]
        let unchanged = try await diff(flags, from: original, to: original)
        let gated = try await diff(flags + ["--fail-on-changes"], from: original, to: renamed)
        #expect(gated.report == unchanged.report)
        #expect(gated.exitCode == .failure)
    }

    // MARK: - callgraph

    private let uncalled = "public class Service {\n    private func helper() {}\n}\n"

    @Test func deadCodeFailsOnlyWithTheFlag() async throws {
        let gated = try await callGraph(["--mode", "deadcode", "--fail-on-findings"], of: uncalled)
        #expect(gated.exitCode == .failure)
        #expect(gated.report.contains("Service.helper"))
        #expect(try await callGraph(["--mode", "deadcode"], of: uncalled).exitCode == .success)
    }

    @Test func aScanWithoutCandidatesPassesTheGate() async throws {
        let clean = try await callGraph(
            ["--mode", "deadcode", "--fail-on-findings"], of: "public class Service {}\n")
        #expect(clean.exitCode == .success)
    }

    @Test(arguments: ["metrics", "cycles"])
    func failOnFindingsOutsideDeadCodeModeIsAUsageError(mode: String) {
        #expect {
            _ = try CLITestSupport.parseCallGraph(["--from", "stored", "--mode", mode, "--fail-on-findings"])
        } throws: { error in
            CLITestSupport.message(for: error).contains("--fail-on-findings requires --mode deadcode")
        }
    }

    @Test func callCyclesFailUnlessNoFailIsPassed() async throws {
        let cyclic = "class Loop {\n    func ping() { pong() }\n    func pong() { ping() }\n}\n"
        let gated = try await callGraph(["--mode", "cycles"], of: cyclic)
        #expect(gated.exitCode == .failure)
        #expect(gated.report.contains("Loop.ping"))
        #expect(try await callGraph(["--mode", "cycles", "--no-fail"], of: cyclic).exitCode == .success)
    }
}
