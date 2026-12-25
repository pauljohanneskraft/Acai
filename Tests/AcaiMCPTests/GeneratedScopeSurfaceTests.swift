import Foundation
import MCP
import Testing
import AcaiTestSupport
import AcaiLibrary
@testable import AcaiMCP

@Suite("MCP: generated scope surface", .timeLimit(.minutes(2)))
struct GeneratedScopeSurfaceTests {

    private var analysingTools: [String] {
        let portable = [
            "acai_analyze", "acai_metrics", "acai_quality", "acai_callgraph",
            "acai_inspect", "acai_dependents", "acai_diff", "acai_diagram"
        ]
        #if os(macOS)
        return portable + ["acai_image", "acai_atlas", "acai_hotspots"]
        #else
        return portable
        #endif
    }

    @Test("Every analysing tool declares includeGenerated")
    func everyAnalysingToolDeclaresTheArgument() throws {
        for name in analysingTools {
            let tool = try #require(
                ToolRegistry.standard.tools.first { $0.name == name }, Comment(rawValue: "no \(name)"))
            let properties = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue)
            #expect(
                properties["includeGenerated"]?.objectValue?["type"]?.stringValue == "boolean",
                Comment(rawValue: "\(name) does not declare includeGenerated."))
        }
    }

    @Test("acai_diagram drops generated types by default and keeps them when opted in")
    func diagramHonoursTheArgument() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            let excluded = MCPTestSupport.firstText(try await MCPTestSupport.callResult(
                "acai_diagram", on: MCPTestSupport.testRegistry, path: dir,
                ["languages": .array([.string("dart")])]))
            #expect(!excluded.contains("GeneratedModel"))

            let included = MCPTestSupport.firstText(try await MCPTestSupport.callResult(
                "acai_diagram", on: MCPTestSupport.testRegistry, path: dir,
                ["languages": .array([.string("dart")]), "includeGenerated": .bool(true)]))
            #expect(included.contains("GeneratedModel"))
        }
    }

    @Test("acai_quality ORs the argument with a rules file that excludes generated types")
    func qualityArgumentWidensTheRulesKey() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            let rules = dir.appendingPathComponent("quality.yml")
            try """
            includeGenerated: false
            budgets:
              - metric: numberOfMethods
                max: 0
            """.write(to: rules, atomically: true, encoding: .utf8)

            #expect(try await qualitySubjects(in: dir, rules: rules, includeGenerated: nil) == ["root.Model"])
            #expect(
                try await qualitySubjects(in: dir, rules: rules, includeGenerated: true)
                    == ["root.GeneratedModel", "root.Model"])
        }
    }

    private func qualitySubjects(in dir: URL, rules: URL, includeGenerated: Bool?) async throws -> [String] {
        var extra: [String: Value] = [
            "rules": .string(rules.path), "languages": .array([.string("dart")])
        ]
        if let includeGenerated { extra["includeGenerated"] = .bool(includeGenerated) }
        let value = try await MCPTestSupport.call(
            "acai_quality", on: MCPTestSupport.testRegistry, path: dir, extra)
        let quality = try #require(value.objectValue?["quality"]?.objectValue)
        return (quality["violations"]?.arrayValue ?? [])
            .compactMap { $0.objectValue?["subject"]?.stringValue }
            .sorted()
    }

    #if os(macOS)
    @Test("acai_image draws generated types only when opted in")
    func imageHonoursTheArgument() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            #expect(try await !imageExceedsOneNode(in: dir, includeGenerated: nil))
            #expect(try await imageExceedsOneNode(in: dir, includeGenerated: true))
        }
    }

    private func imageExceedsOneNode(in dir: URL, includeGenerated: Bool?) async throws -> Bool {
        var extra: [String: Value] = ["languages": .array([.string("dart")]), "maxNodes": .int(1)]
        if let includeGenerated { extra["includeGenerated"] = .bool(includeGenerated) }
        do {
            _ = try await MCPTestSupport.callResult(
                "acai_image", on: MCPTestSupport.testRegistry, path: dir, extra)
            return false
        } catch {
            return GeneratedDartFixture(directory: dir).breachesOneNodeLimit("\(error)")
        }
    }

    @Test("acai_atlas draws generated types on every diagram page only when opted in")
    func atlasHonoursTheArgument() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            #expect(try await atlasPagesOverOneNode(in: dir, includeGenerated: nil).isEmpty)
            #expect(
                try await atlasPagesOverOneNode(in: dir, includeGenerated: true)
                    == ["Call Graph", "Class Diagram"])
        }
    }

    private func atlasPagesOverOneNode(in dir: URL, includeGenerated: Bool?) async throws -> [String] {
        var extra: [String: Value] = [
            "languages": .array([.string("dart")]), "maxNodes": .int(1),
            "output": .string(dir.appendingPathComponent("atlas.pdf").path)
        ]
        if let includeGenerated { extra["includeGenerated"] = .bool(includeGenerated) }
        let value = try await MCPTestSupport.call("acai_atlas", on: MCPTestSupport.testRegistry, path: dir, extra)
        return (value.objectValue?["unrenderedDiagrams"]?.arrayValue ?? [])
            .compactMap(\.stringValue)
            .filter(GeneratedDartFixture(directory: dir).breachesOneNodeLimit)
            .compactMap { $0.split(separator: ":").first.map(String.init) }
            .sorted()
    }

    @Test("acai_hotspots ranks generated files only when opted in")
    func hotspotsHonoursTheArgument() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).commitChurned()

            let languages: [String: Value] = ["languages": .array([.string("dart")])]
            let excluded = try await MCPTestSupport.call(
                "acai_hotspots", on: MCPTestSupport.testRegistry, path: dir, languages)
            #expect(hotspotPaths(excluded).isEmpty)

            let included = try await MCPTestSupport.call(
                "acai_hotspots", on: MCPTestSupport.testRegistry, path: dir,
                languages.merging(["includeGenerated": .bool(true)]) { $1 })
            #expect(hotspotPaths(included) == ["model.g.dart"])
        }
    }

    private func hotspotPaths(_ report: Value) -> [String] {
        (report.objectValue?["hotspots"]?.arrayValue ?? []).compactMap { $0.objectValue?["path"]?.stringValue }
    }
    #endif

    @Test("A rules file with an unrecognised key names it")
    func anUnrecognisedRulesKeyIsNamed() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try GeneratedDartFixture(directory: dir).write()
            let rules = dir.appendingPathComponent("quality.yml")
            try "includeGeneratedTypes: true\n".write(to: rules, atomically: true, encoding: .utf8)
            let error = await #expect(throws: MCPError.self) {
                try await MCPTestSupport.call(
                    "acai_quality", on: MCPTestSupport.testRegistry, path: dir, ["rules": .string(rules.path)])
            }
            #expect("\(String(describing: error))".contains("'includeGeneratedTypes'"))
        }
    }
}
