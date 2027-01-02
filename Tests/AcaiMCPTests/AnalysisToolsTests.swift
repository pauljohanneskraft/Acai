import Foundation
import MCP
import Testing
@testable import AcaiLibrary
@testable import AcaiMCP

/// Covers each tool's output: that it wraps the same engine value the CLI exposes (1:1) and that rows
/// carry `file:line` jump targets. The fixture is Service→Repository, with a deliberately wide method.
@Suite("Analysis Tools")
struct AnalysisToolsTests {
    private let harness = MCPHarness()

    private func engineArtifact(_ dir: URL) async throws -> CodeArtifact {
        try await AnalysisService.standard.analyzeProject(at: dir, allowedLanguages: [])
    }

    /// A JSON number as a `Double`, whether it round-tripped as an integer (`1`) or a fraction — the
    /// encoder drops the decimal on whole values, so `1.0` decodes back as `Value.int(1)`.
    private func number(_ value: Value?) -> Double? {
        value?.doubleValue ?? value?.intValue.map(Double.init)
    }

    @Test func analyzeReportsCountsMatchingTheEngine() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call("acai_analyze", path: dir)
            let object = try #require(value.objectValue)
            let expected = try await engineArtifact(dir)
            #expect(object["typeCount"]?.intValue == expected.flattened().count)
            #expect(object["relationshipCount"]?.intValue == expected.relationships.count)
            #expect(number(object["parseHealthScore"]) == 1)
        }
    }

    @Test func metricsWrapsComputeMetrics() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call("acai_metrics", path: dir)
            let object = try #require(value.objectValue)
            let metrics = try #require(object["metrics"]?.objectValue)
            let expected = try await engineArtifact(dir).computeMetrics()
            #expect(metrics["types"]?.arrayValue?.count == expected.types.count)
            #expect(metrics["modules"] != nil)
            #expect(number(object["health"]?.objectValue?["score"]) == 1)
        }
    }

    @Test func inspectRowsCarryFileAndLine() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call("acai_inspect", path: dir)
            let rows = try #require(value.objectValue?["types"]?.arrayValue)
            #expect(rows.contains { $0.objectValue?["qualifiedName"]?.stringValue == "root.Service" })
            let service = try #require(rows.first { $0.objectValue?["qualifiedName"]?.stringValue == "root.Service" })
            let location = try #require(service.objectValue?["location"]?.objectValue)
            #expect(location["filePath"]?.stringValue?.hasSuffix("Sample.swift") == true)
            #expect(location["line"]?.intValue != nil)
            #expect(value.objectValue?["health"] != nil)
        }
    }

    @Test func inspectRowsCarryDocumentationAndOmitItWhereThereIsNone() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeDocumentedSwiftSource(in: dir)
            let value = try await harness.call("acai_inspect", path: dir)
            let rows = try #require(value.objectValue?["types"]?.arrayValue)

            let repository = try #require(
                rows.first { $0.objectValue?["qualifiedName"]?.stringValue == "root.Repository" })
            #expect(repository.objectValue?["documentation"]?.stringValue == "Stores and retrieves orders.")
            let members = try #require(repository.objectValue?["members"]?.arrayValue)
            let save = try #require(members.first { $0.objectValue?["name"]?.stringValue == "save" })
            #expect(save.objectValue?["documentation"]?.stringValue == "Writes the order to disk.")
            let load = try #require(members.first { $0.objectValue?["name"]?.stringValue == "load" })
            #expect(load.objectValue?["documentation"] == nil)

            let undocumented = try #require(
                rows.first { $0.objectValue?["qualifiedName"]?.stringValue == "root.Undocumented" })
            #expect(undocumented.objectValue?["documentation"] == nil)
        }
    }

    @Test(arguments: [("publicVars", "radius"), ("overrides", "draw")])
    func anInspectMemberFacetKeepsOnlyItsOwnMembers(facet: String, member: String) async throws {
        try await harness.withTempDirectory { dir in
            try "public class Circle: Shape { public var radius = 1; override func draw() {} }"
                .write(to: dir.appendingPathComponent("Circle.swift"), atomically: true, encoding: .utf8)
            let value = try await harness.call("acai_inspect", path: dir, [facet: .bool(true)])
            let rows = try #require(value.objectValue?["types"]?.arrayValue)
            let members = rows.flatMap { $0.objectValue?["members"]?.arrayValue ?? [] }
            #expect(members.map { $0.objectValue?["name"]?.stringValue } == [member])
        }
    }

    @Test func dependentsReportsBlastRadiusWithDependents() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call(
                "acai_dependents", path: dir, ["type": .string("Repository")])
            let object = try #require(value.objectValue?["dependents"]?.objectValue)
            #expect(object["found"]?.boolValue == true)
            #expect((object["blastRadius"]?.intValue ?? 0) >= 1)
            #expect(value.objectValue?["health"] != nil)
        }
    }

    @Test func qualityDefaultBudgetsFlagTheWideParameterList() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            // No rules → the built-in curated smell budgets; the wide method breaches maxParameters.
            let value = try await harness.call("acai_quality", path: dir)
            let findings = try #require(value.objectValue?["quality"]?.objectValue?["violations"]?.arrayValue)
            #expect(findings.contains { ($0.objectValue?["message"]?.stringValue ?? "").contains("maxParameters") })
            #expect(value.objectValue?["health"] != nil)
        }
    }

    @Test func callGraphDeadCodeModeReturnsCandidatesAndCoverage() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call(
                "acai_callgraph", path: dir, ["mode": .string("deadcode")])
            let object = try #require(value.objectValue?["deadCode"]?.objectValue)
            #expect(object["candidates"]?.arrayValue != nil)
            #expect(object["coverage"] != nil)
            #expect(object["scannedKinds"] == .array([.string("method"), .string("initializer"), .string("subscript")]))
            #expect(value.objectValue?["health"] != nil)
        }
    }

    @Test func callGraphMetricsModeReportsNodes() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call("acai_callgraph", path: dir)
            let object = try #require(value.objectValue?["callGraph"]?.objectValue)
            #expect((object["nodes"]?.arrayValue?.count ?? 0) >= 1)
            #expect(object["coverage"] != nil)
            #expect(value.objectValue?["health"] != nil)
        }
    }

    @Test func qualityExploreListsCycles() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            // Explore mode lists dependency cycles; the fixture is acyclic, but the report is well-formed.
            let value = try await harness.call(
                "acai_quality", path: dir,
                ["explore": .bool(true), "scope": .string("modules")])
            #expect(value.objectValue?["quality"]?.objectValue?["violations"]?.arrayValue != nil)
        }
    }

    @Test func refreshMustBeABooleanNotAString() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            // A stringified `"true"` must not silently decode as `false` and serve a stale snapshot.
            await #expect(throws: (any Error).self) {
                _ = try await harness.call(
                    "acai_metrics", path: dir, ["refresh": .string("true")])
            }
        }
    }

    @Test func qualityRejectsAMissingRulesFile() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let missing = dir.appendingPathComponent("does-not-exist.yml")
            await #expect(throws: (any Error).self) {
                _ = try await harness.call(
                    "acai_quality", path: dir, ["rules": .string(missing.path)])
            }
        }
    }

    @Test func analyzeHealthReportsAPerfectScoreForCleanParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let value = try await harness.call(
                "acai_analyze", path: dir, ["health": .bool(true)])
            #expect(number(value.objectValue?["score"]) == 1)
        }
    }

    @Test func metricsHealthReflectsLowTrustParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeLowTrustSwiftSource(in: dir)
            let value = try await harness.call("acai_metrics", path: dir)
            #expect(number(value.objectValue?["health"]?.objectValue?["score"]) ?? 1 < 1)
        }
    }

    @Test func qualityHealthReflectsLowTrustParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeLowTrustSwiftSource(in: dir)
            let value = try await harness.call("acai_quality", path: dir)
            #expect(number(value.objectValue?["health"]?.objectValue?["score"]) ?? 1 < 1)
        }
    }

    @Test func callGraphHealthReflectsLowTrustParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeLowTrustSwiftSource(in: dir)
            let value = try await harness.call("acai_callgraph", path: dir)
            #expect(number(value.objectValue?["health"]?.objectValue?["score"]) ?? 1 < 1)
        }
    }

    @Test func inspectHealthReflectsLowTrustParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeLowTrustSwiftSource(in: dir)
            let value = try await harness.call("acai_inspect", path: dir)
            #expect(number(value.objectValue?["health"]?.objectValue?["score"]) ?? 1 < 1)
        }
    }

    @Test func dependentsHealthReflectsLowTrustParse() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeLowTrustSwiftSource(in: dir)
            let value = try await harness.call(
                "acai_dependents", path: dir, ["type": .string("Broken")])
            #expect(number(value.objectValue?["health"]?.objectValue?["score"]) ?? 1 < 1)
        }
    }

    @Test func qualityEvaluatesARulesFile() async throws {
        try await harness.withTempDirectory { dir in
            try harness.writeSampleSwiftSource(in: dir)
            let rules = dir.appendingPathComponent("quality.yml")
            try "budgets: []\n".write(to: rules, atomically: true, encoding: .utf8)
            let value = try await harness.call(
                "acai_quality", path: dir, ["rules": .string(rules.path)])
            #expect(value.objectValue != nil)
        }
    }
}
