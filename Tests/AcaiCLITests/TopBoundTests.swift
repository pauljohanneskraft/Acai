import Foundation
import Testing
import AcaiCore
@testable import AcaiCLI

/// `--top` bounds the ranked rows in human *and* JSON output, so a large codebase answers without
/// the caller paging through its tail — and bounds them by the same ranking on both.
@Suite("Top bound", .timeLimit(.minutes(2)))
struct TopBoundTests {

    private func writeFiveTypes(in dir: URL) throws {
        // Each type depends on one fewer collaborator than the last, so fan-out ranks them A…E.
        let collaborators = (1...5).map { "class Leaf\($0) {}" }.joined(separator: "\n")
        let types = (1...5).map { index in
            let properties = (1...(6 - index)).map { "    let leaf\($0): Leaf\($0) = Leaf\($0)()" }
            return "class Type\(index) {\n" + properties.joined(separator: "\n") + "\n}"
        }
        try (collaborators + "\n" + types.joined(separator: "\n") + "\n").write(
            to: dir.appendingPathComponent("Types.swift"), atomically: true, encoding: .utf8)
    }

    private func metricsJSON(_ extra: [String], in dir: URL, named name: String) async throws -> [String: Any] {
        let output = dir.appendingPathComponent(name)
        var cmd = try CLITestSupport.parseMetrics(
            ["--source", dir.path, "--language", "swift", "--format", "json",
             "--output", output.path] + extra)
        try await cmd.run()
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: output))
        return try #require(object as? [String: Any])
    }

    @Test func metricsJSONIsBoundedAndRankedByTop() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try writeFiveTypes(in: dir)
            let unbounded = try await metricsJSON([], in: dir, named: "all.json")
            let bounded = try await metricsJSON(["--top", "2"], in: dir, named: "top2.json")

            let allTypes = try #require((unbounded["metrics"] as? [String: Any])?["types"] as? [[String: Any]])
            let topTypes = try #require((bounded["metrics"] as? [String: Any])?["types"] as? [[String: Any]])
            #expect(allTypes.count > 2)
            #expect(topTypes.count == 2)
            #expect(topTypes.compactMap { $0["name"] as? String } == ["root.Type1", "root.Type2"])
        }
    }

    /// `Type1` depends on every leaf, `Leaf1` is depended on by every type, so the two rankings have
    /// different winners and a bounded JSON report has to honour `--sort`.
    @Test func metricsJSONRespectsTheSortKeyItIsBoundedBy() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try writeFiveTypes(in: dir)
            let byFanOut = try await metricsJSON(["--top", "1"], in: dir, named: "byFanOut.json")
            let byFanIn = try await metricsJSON(
                ["--top", "1", "--sort", "fanIn"], in: dir, named: "byFanIn.json")

            #expect(try topTypeName(byFanOut) == "root.Type1")
            #expect(try topTypeName(byFanIn) == "root.Leaf1")
        }
    }

    private func topTypeName(_ payload: [String: Any]) throws -> String {
        let types = try #require((payload["metrics"] as? [String: Any])?["types"] as? [[String: Any]])
        #expect(types.count == 1)
        return try #require(types.first?["name"] as? String)
    }

    @Test func callGraphJSONIsBoundedByTop() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let all = try await callGraphNodes([], in: dir, named: "all.json")
            let bounded = try await callGraphNodes(["--top", "1"], in: dir, named: "top1.json")
            #expect(all.count > 1)
            #expect(bounded.count == 1)
            #expect(bounded.first == all.first)
        }
    }

    private func callGraphNodes(_ extra: [String], in dir: URL, named name: String) async throws -> [String] {
        let output = dir.appendingPathComponent(name)
        var cmd = try CLITestSupport.parseCallGraph(
            ["--source", dir.path, "--language", "swift", "--format", "json",
             "--output", output.path] + extra)
        try await cmd.run()
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: output))
        let payload = try #require(object as? [String: Any])
        let callGraph = try #require(payload["callGraph"] as? [String: Any])
        return try #require(callGraph["nodes"] as? [[String: Any]]).compactMap { $0["id"] as? String }
    }

    /// `nodeCount` describes the whole graph, so a bounded report still says how big it was.
    @Test func aBoundedCallGraphStillReportsTheWholeGraphsSize() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let output = dir.appendingPathComponent("top1.json")
            var cmd = try CLITestSupport.parseCallGraph(
                ["--source", dir.path, "--language", "swift", "--format", "json",
                 "--top", "1", "--output", output.path])
            try await cmd.run()
            let payload = try #require(
                try JSONSerialization.jsonObject(with: Data(contentsOf: output)) as? [String: Any])
            let callGraph = try #require(payload["callGraph"] as? [String: Any])
            #expect((callGraph["nodeCount"] as? Int ?? 0) > 1)
            #expect((callGraph["nodes"] as? [[String: Any]])?.count == 1)
        }
    }
}
