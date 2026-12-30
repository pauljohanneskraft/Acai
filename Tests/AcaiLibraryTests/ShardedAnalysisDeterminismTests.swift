import Foundation
import Testing
import AcaiArtifactGenerator
import AcaiLibrary
import AcaiTestSupport

/// Finishes a pass's shards in the opposite order, which any reliance on completion order gives away.
private struct ReversedShardExecutor: ShardExecutor {
    func run(shards count: Int, _ work: @escaping @Sendable (Int) -> Void) {
        for shard in (0..<count).reversed() { work(shard) }
    }
}

@Suite("Sharded analysis determinism")
struct ShardedAnalysisDeterminismTests {

    /// Generated Swift and Java beside the golden fixtures, which add the other languages, calls and ambiguous names.
    private func writeCorpus(into root: URL) throws {
        try FileManager.default.copyItem(at: RepositoryPaths().fixtures(for: "AcaiParserGoldenTests"), to: root)
        for language in SourceCorpusGenerator.Language.allCases {
            let shape = SourceCorpusGenerator.Shape(
                files: 150, typesPerFile: 2, extensionsPerFile: 1, sameNamedNestedTypesPerFile: 1)
            try SourceCorpusGenerator(shape: shape, language: language, seed: 540)
                .write(into: root.appendingPathComponent("Generated-\(language.rawValue)", isDirectory: true))
        }
    }

    private func analysisJSON(of root: URL, with service: AnalysisService) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(try await service.analyzeProject(at: root, allowedLanguages: []))
    }

    private func service(
        parsing limit: Int? = nil, on executor: any ShardExecutor = ConcurrentShardExecutor.standard
    ) -> AnalysisService {
        AnalysisService(
            parsers: AnalysisService.standard.parsers, projectDiscovery: AnalysisService.standard.projectDiscovery,
            fileParsingConcurrencyLimit: limit, shardExecutor: executor)
    }

    @Test func theOutputDoesNotDependOnConcurrencyOrShardOrder() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AcaiShardedDeterminism-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try writeCorpus(into: root)

        let serial = try await analysisJSON(
            of: root, with: service(parsing: 1, on: ConcurrentShardExecutor(maximumWorkers: 1)))

        #expect(serial.count > 100_000)
        #expect(try await analysisJSON(of: root, with: service()) == serial)
        #expect(try await analysisJSON(of: root, with: service(on: ReversedShardExecutor())) == serial)
    }
}
