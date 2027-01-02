import ArgumentParser
import Foundation
import Testing
@testable import AcaiCLI

@Suite("Inspect Command")
struct InspectCommandTests {

    @Test func requiresFromOrSource() throws {
        #expect {
            _ = try CLIRunner().parseInspect([])
        } throws: { error in
            CLIRunner().message(for: error).contains("Either --from or --source")
        }
    }

    @Test func emitsTypesAndMembersWithLocations() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.json")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"qualifiedName\""))
            #expect(contents.contains("Service"))
            #expect(contents.contains("\"members\""))
            #expect(contents.contains("\"filePath\""))
            #expect(contents.contains("\"line\""))
        }
    }

    @Test func humanReportCarriesDocumentationAsCommentLines() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeDocumentedSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.txt")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "human", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("  // Stores and retrieves orders."))
            #expect(contents.contains("    // Writes the order to disk."))
        }
    }

    @Test func humanReportLeavesAnUndocumentedDeclarationWithoutAPlaceholder() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeDocumentedSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.txt")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "human", "--output", output.path])
            try await cmd.run()
            let lines = try String(contentsOf: output, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            // No comment line, blank or placeholder, follows an undocumented declaration.
            let index = try #require(lines.firstIndex { $0.contains("Undocumented [") })
            #expect(lines[index + 1].hasPrefix("  - run"))
            #expect(!lines[index + 2].contains("//"))
        }
    }

    @Test func jsonReportCarriesDocumentationOnTypesAndMembers() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeDocumentedSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.json")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"documentation\""))
            #expect(contents.contains("Stores and retrieves orders."))
            #expect(contents.contains("Writes the order to disk."))
        }
    }

    @Test func memberFilterNarrowsToMatchingTypes() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.json")
            // No member has 5+ parameters, so the active member filter drops every type.
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift",
                 "--member-kind", "method", "--min-parameters", "5", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"types\""))
            #expect(!contents.contains("\"qualifiedName\""))
        }
    }

    @Test(arguments: [("--public-vars", "radius"), ("--overrides", "draw")])
    func aMemberFlagKeepsOnlyItsOwnMembers(flag: String, member: String) async throws {
        try await CLIRunner().withTempDirectory { dir in
            try "public class Circle: Shape { public var radius = 1; override func draw() {} }"
                .write(to: dir.appendingPathComponent("Circle.swift"), atomically: true, encoding: .utf8)
            let output = dir.appendingPathComponent("inspect.json")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", flag, "--format", "json", "--output", output.path])
            try await cmd.run()
            let report = try #require(
                try JSONSerialization.jsonObject(with: Data(contentsOf: output)) as? [String: Any])
            let types = try #require(report["types"] as? [[String: Any]])
            let members = types.flatMap { $0["members"] as? [[String: Any]] ?? [] }
            #expect(members.map { $0["name"] as? String } == [member])
        }
    }

    @Test func healthFieldIsPerfectOnCleanParse() async throws {
        try await CLIRunner().withTempDirectory { dir in
            try CLIRunner().writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("inspect.json")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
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
            let output = dir.appendingPathComponent("inspect.json")
            var cmd = try CLIRunner().parseInspect(
                ["--source", dir.path, "--language", "swift", "--format", "json", "--output", output.path])
            try await cmd.run()
            let contents = try String(contentsOf: output, encoding: .utf8)
            #expect(contents.contains("\"health\""))
            #expect(!contents.contains("\"score\":1"))
        }
    }
}
