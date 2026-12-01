import Foundation
import MCP
import Testing
import AcaiLibrary
@testable import AcaiMCP

/// Every tool that analyses a source tree takes `includeGenerated`, spelled as the CLI's
/// `--include-generated` is. Dart is the fixture language because its `LanguageConfiguration` carries
/// a `generatedCodeFilter` (`.g.dart`); Swift's does not.
@Suite("MCP: generated scope surface", .timeLimit(.minutes(2)))
struct GeneratedScopeSurfaceTests {

    private let analysingTools = [
        "acai_analyze", "acai_metrics", "acai_quality", "acai_callgraph",
        "acai_inspect", "acai_dependents", "acai_diff", "acai_diagram"
    ]

    private func writeDartSource(in directory: URL) throws {
        try "class Model {\n  void run() {}\n}\n".write(
            to: directory.appendingPathComponent("model.dart"), atomically: true, encoding: .utf8)
        try "class GeneratedModel {\n  void run() {}\n}\n".write(
            to: directory.appendingPathComponent("model.g.dart"), atomically: true, encoding: .utf8)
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
            try writeDartSource(in: dir)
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
            try writeDartSource(in: dir)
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
}
