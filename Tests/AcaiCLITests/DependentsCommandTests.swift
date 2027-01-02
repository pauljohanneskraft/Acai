import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

@Suite("Dependents Command")
struct DependentsCommandTests {

    @Test func requiresFromOrSource() throws {
        #expect {
            _ = try CLIRunner().parseDependents(["SomeType"])
        } throws: { error in
            CLIRunner().message(for: error).contains("Either --from or --source")
        }
    }

    @Test func reportsDependentsForKnownType() async throws {
        try await CLIRunner().withTempDirectory { dir in
            // Service depends on Repository, so Repository's blast radius includes Service.
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("dependents.json")
            var cmd = try CLIRunner().parseDependents(
                ["Repository", "--source", dir.path, "--language", "swift",
                 "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"found\":true"))
            #expect(contents.contains("Service"))
            #expect(contents.contains("\"blastRadius\""))
        }
    }

    @Test func healthFieldIsPerfectOnCleanParse() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("dependents.json")
            var cmd = try CLIRunner().parseDependents(
                ["Repository", "--source", dir.path, "--language", "swift",
                 "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"health\""))
            #expect(contents.contains("\"score\":1"))
            #expect(contents.contains("\"diagnosticCount\":0"))
        }
    }

    @Test func healthFieldReflectsLowTrustParse() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeLowTrustSwiftSource(in: dir)
            let output = dir.appendingPathComponent("dependents.json")
            var cmd = try CLIRunner().parseDependents(
                ["Broken", "--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"health\""))
            #expect(!contents.contains("\"score\":1"))
        }
    }

    @Test func theRemovedImpactAliasIsNoLongerACommand() {
        #expect(throws: (any Error).self) {
            try AcaiCommand.parseAsRoot(["impact", "SomeType", "--from", "x.json"])
        }
        #expect(!AcaiCommand.helpMessage().contains("impact"))
    }
}
