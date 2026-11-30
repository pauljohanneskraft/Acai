import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

@Suite("CallGraph Command")
struct CallGraphCommandTests {

    @Test func callgraphRequiresFromOrSource() throws {
        #expect {
            _ = try CLITestSupport.parseCallGraph([])
        } throws: { error in
            CLITestSupport.message(for: error).contains("Either --from or --source")
        }
    }

    @Test func rejectsMalformedScope() throws {
        #expect {
            _ = try CLITestSupport.parseCallGraph(
                ["--source", CLITestSupport.nonexistentPath(), "--mode", "cycles", "--scope", "bogus"])
        } throws: { error in
            CLITestSupport.message(for: error).contains("type:Name")
        }
    }

    @Test func metricsModeEmitsMetricsJSON() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("callgraph.json")
            // metrics is the default mode.
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"coverage\""))
            #expect(contents.contains("\"fanIn\""))
            #expect(contents.contains("\"fanOut\""))
        }
    }

    @Test func cyclesModeReportsNoneForAcyclicSource() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("cycles.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--mode", "cycles",
                 "--format", "json", "--output", output.path])
            // Sample source (Service → Repository) has no call cycle, so no failure exit.
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.hasPrefix("{"))
            #expect(contents.contains("\"cycles\""))
        }
    }

    @Test func deadcodeModeReportsCandidatesAndCoverage() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            // `helper()` is private and never called → a dead-code candidate.
            let source = """
            public class Service {
                private func helper() {}
            }
            """
            try source.write(
                to: dir.appendingPathComponent("Service.swift"), atomically: true, encoding: .utf8)
            let output = dir.appendingPathComponent("deadcode.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--mode", "deadcode",
                 "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"coverage\""))
            #expect(contents.contains("\"candidates\""))
            #expect(contents.contains("Service.helper"))
            let json = try JSONSerialization.jsonObject(with: Data(contents.utf8)) as? [String: Any]
            let deadCode = json?["deadCode"] as? [String: Any]
            #expect(deadCode?["scannedKinds"] as? [String] == ["method", "initializer", "subscript"])
        }
    }

    @Test func deadcodeHumanHeaderNamesTheScannedKinds() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try "public class Service {}".write(
                to: dir.appendingPathComponent("Service.swift"), atomically: true, encoding: .utf8)
            let output = dir.appendingPathComponent("deadcode.txt")
            var cmd = try CLITestSupport.parseCallGraph([
                "--source", dir.path, "--language", "swift", "--mode", "deadcode", "--format", "human",
                "--output", output.path
            ])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("Scanned: methods, initializers, subscripts."))
        }
    }

    @Test func deadcodeModeReportsUncalledStaticCFunction() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            // `unused` has internal linkage (`static`) and is never called → a dead-code candidate.
            let source = """
            static int unused(int a) {
                return a * 2;
            }

            int publicApi(int a) {
                return a + 1;
            }
            """
            try source.write(to: dir.appendingPathComponent("linkage.c"), atomically: true, encoding: .utf8)
            let output = dir.appendingPathComponent("deadcode.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "c", "--mode", "deadcode",
                 "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("unused"))
            #expect(!contents.contains("publicApi"))
        }
    }

    @Test func deadcodeModeReportsNothingWhenStaticCFunctionIsCalled() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            let source = """
            static int helper(int a) {
                return a * 2;
            }

            int publicApi(int a) {
                return helper(a);
            }
            """
            try source.write(to: dir.appendingPathComponent("linkage.c"), atomically: true, encoding: .utf8)
            let output = dir.appendingPathComponent("deadcode.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "c", "--mode", "deadcode",
                 "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(!contents.contains("helper"))
        }
    }

    @Test func healthFieldIsPerfectOnCleanParse() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("callgraph.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"health\""))
            #expect(contents.contains("\"score\" : 1"))
            #expect(contents.contains("\"diagnosticCount\" : 0"))
        }
    }

    @Test func healthFieldReflectsLowTrustParse() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeLowTrustSwiftSource(in: dir)
            let output = dir.appendingPathComponent("callgraph.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"health\""))
            #expect(!contents.contains("\"score\" : 1"))
        }
    }
}
