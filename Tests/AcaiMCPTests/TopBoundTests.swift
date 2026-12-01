import Foundation
import MCP
import Testing
import AcaiLibrary
@testable import AcaiMCP

/// `acai_metrics` and `acai_callgraph` take `top`, the `--top` twin, so a large codebase answers
/// without filling the context with the tail of a ranking.
@Suite("MCP: top bound", .timeLimit(.minutes(2)))
struct TopBoundTests {

    private func writeFiveTypes(in dir: URL) throws {
        let collaborators = (1...5).map { "class Leaf\($0) {}" }.joined(separator: "\n")
        let types = (1...5).map { index in
            let properties = (1...(6 - index)).map { "    let leaf\($0): Leaf\($0) = Leaf\($0)()" }
            return "class Type\(index) {\n" + properties.joined(separator: "\n") + "\n}"
        }
        try (collaborators + "\n" + types.joined(separator: "\n") + "\n").write(
            to: dir.appendingPathComponent("Types.swift"), atomically: true, encoding: .utf8)
    }

    @Test("Both tools declare top")
    func bothToolsDeclareTop() throws {
        for name in ["acai_metrics", "acai_callgraph"] {
            let tool = try #require(
                ToolRegistry.standard.tools.first { $0.name == name }, Comment(rawValue: "no \(name)"))
            let properties = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue)
            #expect(
                properties["top"]?.objectValue?["type"]?.stringValue == "integer",
                Comment(rawValue: "\(name) does not declare top."))
        }
    }

    @Test("acai_metrics bounds its types to the top N, ranked worst-first")
    func metricsBoundsItsTypes() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try writeFiveTypes(in: dir)
            let all = try await metricTypeNames(in: dir, top: nil)
            let bounded = try await metricTypeNames(in: dir, top: 2)
            #expect(all.count > 2)
            #expect(bounded == ["root.Type1", "root.Type2"])
        }
    }

    @Test("acai_callgraph bounds its nodes to the top N while still reporting the graph's size")
    func callGraphBoundsItsNodes() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let unbounded = try await callGraph(in: dir, top: nil)
            let bounded = try await callGraph(in: dir, top: 1)

            #expect((unbounded["nodes"]?.arrayValue?.count ?? 0) > 1)
            #expect(bounded["nodes"]?.arrayValue?.count == 1)
            #expect(bounded["nodeCount"]?.intValue == unbounded["nodeCount"]?.intValue)
        }
    }

    private func metricTypeNames(in dir: URL, top: Int?) async throws -> [String] {
        var extra: [String: Value] = [:]
        if let top { extra["top"] = .int(top) }
        let value = try await MCPTestSupport.call(
            "acai_metrics", on: MCPTestSupport.testRegistry, path: dir, extra)
        let metrics = try #require(value.objectValue?["metrics"]?.objectValue)
        return (metrics["types"]?.arrayValue ?? []).compactMap { $0.objectValue?["name"]?.stringValue }
    }

    private func callGraph(in dir: URL, top: Int?) async throws -> [String: Value] {
        var extra: [String: Value] = [:]
        if let top { extra["top"] = .int(top) }
        let value = try await MCPTestSupport.call(
            "acai_callgraph", on: MCPTestSupport.testRegistry, path: dir, extra)
        return try #require(value.objectValue?["callGraph"]?.objectValue)
    }
}
