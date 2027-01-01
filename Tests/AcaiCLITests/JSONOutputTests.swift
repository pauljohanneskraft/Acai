import ArgumentParser
import Foundation
import Testing
import AcaiCore
import AcaiLibrary
import AcaiTestSupport
@testable import AcaiCLI

@Suite("JSON output", .timeLimit(.minutes(1)))
struct JSONOutputTests {

    private final class CountingSink: ReportSink, @unchecked Sendable {
        private(set) var texts: [String] = []
        private(set) var chunks: [Data] = []

        var contents: Data { chunks.reduce(into: Data()) { $0.append($1) } }

        func write(_ text: String) {
            texts.append(text)
        }

        func write(_ data: Data) {
            chunks.append(data)
        }
    }

    private struct PassRecordingExecutor: ShardExecutor {
        let sink: CountingSink
        let passes = Locked<[(batches: Int, earlierWrites: Int)]>([])

        func run(shards count: Int, _ work: @escaping @Sendable (Int) -> Void) {
            passes.withValue { $0.append((count, sink.chunks.count)) }
            for shard in 0..<count { work(shard) }
        }
    }

    private func withArtifact(_ body: (CodeArtifact) throws -> Void) async throws {
        try await CLITestSupport.withTempDirectory { directory in
            try """
            class First { let second = Second(); func run() { second.save() } }
            class Second { let third = Third(); func save() {} }
            class Third { let note = "a/b \\"é\\"" }
            func one() {}
            func two() {}
            func three() {}
            let firstGlobal = 1
            let secondGlobal = 2
            let thirdGlobal = 3
            """.write(
                to: directory.appendingPathComponent("Sample.swift"), atomically: true, encoding: .utf8)
            try body(try await AnalysisService.standard.analyzeProject(at: directory, allowedLanguages: []))
        }
    }

    private func wholeDocument(_ artifact: CodeArtifact) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(artifact)
    }

    @Test func encodedBytesNeverBecomeText() async throws {
        try await withArtifact { artifact in
            for pretty in [false, true] {
                let artifactSink = CountingSink()
                try RenderedReport.json(artifact, pretty: pretty).write(to: artifactSink)
                #expect(artifactSink.texts.isEmpty)
                #expect(try JSONDecoder().decode(CodeArtifact.self, from: artifactSink.contents) == artifact)

                let healthSink = CountingSink()
                try RenderedReport.json(HealthCheck(artifact: artifact).report, pretty: pretty).write(to: healthSink)
                #expect(healthSink.texts.isEmpty)
                #expect(healthSink.chunks.count == 1)
            }
        }
    }

    @Test func withoutAPathTheReportGoesToStandardOutput() async throws {
        try await withArtifact { artifact in
            let json = CountingSink()
            try RenderedReport.json(artifact, pretty: false)
                .writeOutput(to: nil, label: "analysis", standardOutput: json)
            #expect(json.contents == (try wholeDocument(artifact)))
            #expect(json.texts == ["\n"])

            let text = CountingSink()
            try RenderedReport.text("report").writeOutput(to: nil, label: "report", standardOutput: text)
            #expect(text.texts == ["report", "\n"])
        }
    }

    @Test(arguments: [1, 2, 3, 256], [1, 2, 64])
    func batchesJoinToTheWholeDocument(batchSize: Int, batchesPerWrite: Int) async throws {
        try await withArtifact { artifact in
            try #require(artifact.types.count == 3 && artifact.relationships.count > 1)
            try #require(artifact.freestandingFunctions.count == 3 && artifact.globalVariables.count == 3)
            let sink = CountingSink()
            try ArtifactJSONReport(artifact: artifact, batchSize: batchSize, batchesPerWrite: batchesPerWrite)
                .write(to: sink)
            #expect(sink.contents == (try wholeDocument(artifact)))
        }
    }

    @Test func everyBatchIsAShardOfItsOwn() async throws {
        try await withArtifact { artifact in
            let sink = CountingSink()
            let executor = PassRecordingExecutor(sink: sink)
            try ArtifactJSONReport(artifact: artifact, batchSize: 1, shardExecutor: executor).write(to: sink)
            #expect(executor.passes.value.map(\.batches) == [3, 3, artifact.relationships.count, 3])
        }
    }

    @Test func onlyTheBatchesOfOneWriteAreEncodedAhead() async throws {
        try await withArtifact { artifact in
            let sink = CountingSink()
            let executor = PassRecordingExecutor(sink: sink)
            try ArtifactJSONReport(
                artifact: artifact, batchSize: 1, batchesPerWrite: 2, shardExecutor: executor
            ).write(to: sink)
            let passes = executor.passes.value
            #expect(passes.allSatisfy { $0.batches <= 2 })
            #expect(Set(passes.map(\.earlierWrites)).count == passes.count)
        }
    }

    @Test func anEmptyArtifactMatchesTheWholeDocument() throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
        let sink = CountingSink()
        try ArtifactJSONReport(artifact: artifact).write(to: sink)
        #expect(sink.contents == (try wholeDocument(artifact)))
    }

    @Test func noWriteHoldsMoreThanOneBatch() async throws {
        try await withArtifact { artifact in
            let sink = CountingSink()
            try ArtifactJSONReport(artifact: artifact, batchSize: 1).write(to: sink)
            let largestType = try #require(artifact.types.map { try JSONEncoder().encode($0).count }.max())
            let largestChunk = try #require(sink.chunks.map(\.count).max())
            #expect(largestChunk <= largestType)

            let rendered = CountingSink()
            try RenderedReport.json(artifact, pretty: false).write(to: rendered)
            #expect(rendered.chunks.count > 1)
        }
    }

    @Test func repeatedWritesAreIdentical() async throws {
        try await withArtifact { artifact in
            let first = CountingSink()
            let second = CountingSink()
            try RenderedReport.json(artifact, pretty: false).write(to: first)
            try RenderedReport.json(artifact, pretty: false).write(to: second)
            #expect(first.contents == second.contents)
            #expect(first.contents.starts(with: Data(#"{"freestandingFunctions":[{"accessLevel""#.utf8)))
        }
    }

    @Test(arguments: [false, true])
    func reportKeysAreSorted(pretty: Bool) throws {
        let names = (0..<20).map { "key\(String(format: "%02d", $0))" }
        let report = Dictionary(uniqueKeysWithValues: names.map { ($0, 0) })
        let sink = CountingSink()
        try RenderedReport.json(report, pretty: pretty).write(to: sink)
        let text = try #require(String(bytes: sink.contents, encoding: .utf8))
        #expect(text.matches(of: /key\d\d/).map { String($0.output) } == names)
    }

    private func output(of arguments: [String], in directory: URL) async throws -> Data {
        let file = directory.appendingPathComponent("\(UUID().uuidString).json")
        var command = try AcaiCommand.parseAsRoot(arguments + ["--format", "json", "--output", file.path])
        if var asynchronous = command as? any AsyncParsableCommand {
            try await asynchronous.run()
        } else {
            try command.run()
        }
        return try Data(contentsOf: file)
    }

    private func expectOnlyPrettyIsIndented(_ arguments: [String], in directory: URL) async throws {
        let compact = try await output(of: arguments, in: directory)
        let pretty = try await output(of: arguments + ["--pretty"], in: directory)
        #expect(!compact.contains(UInt8(ascii: "\n")))
        #expect(String(bytes: pretty, encoding: .utf8)?.contains("\n  ") == true)
        let reindented = try JSONSerialization.jsonObject(with: pretty) as? NSDictionary
        #expect(try JSONSerialization.jsonObject(with: compact) as? NSDictionary == reindented)
    }

    private func withSourceDirectory(_ body: (_ source: URL, _ outputs: URL) async throws -> Void) async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let source = directory.appendingPathComponent("source")
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            try CLITestSupport.writeSampleSwiftSource(in: source)
            try await body(source, directory)
        }
    }

    @Test(arguments: [
        ["analyze"], ["analyze", "--health"], ["metrics"], ["quality", "--explore"], ["inspect"],
        ["inspect", "--enums"], ["callgraph"], ["callgraph", "--mode", "cycles"],
        ["callgraph", "--mode", "deadcode"], ["dependents", "Repository"]
    ])
    func onlyPrettyOutputIsIndented(command: [String]) async throws {
        try await withSourceDirectory { source, outputs in
            try await expectOnlyPrettyIsIndented(command + ["--source", source.path], in: outputs)
        }
    }

    @Test func onlyAPrettyDiffIsIndented() async throws {
        try await withSourceDirectory { source, outputs in
            try await expectOnlyPrettyIsIndented(
                ["diff", "--source-old", source.path, "--source-new", source.path], in: outputs)
        }
    }

    #if os(macOS)
    @Test func onlyAPrettyHotspotsReportIsIndented() async throws {
        try await withSourceDirectory { source, outputs in
            let git = GitRepositoryFixture(directory: source)
            try git.initialize()
            try git.commitAll("Initial")
            try await expectOnlyPrettyIsIndented(["hotspots", "--source", source.path], in: outputs)
        }
    }
    #endif
}
