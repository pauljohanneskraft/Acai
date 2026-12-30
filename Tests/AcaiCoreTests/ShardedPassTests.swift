import Foundation
import Testing
@testable import AcaiCore

/// One type with a property and a supertype, one edge and one function per file; `B…` is another language.
private struct ShardFixtureParser: CodeParser {
    let language: CodeArtifact.SourceLanguage
    let fileExtensions: [String]
    var configuration: LanguageConfiguration { LanguageConfiguration() }

    func parse(source: String, fileName: String) -> CodeArtifact {
        let location = SourceLocation(filePath: fileName, line: 1, column: 1)
        let type = TypeDeclaration(
            id: source, name: source, qualifiedName: source, kind: .class, accessLevel: .public,
            inheritedTypes: [TypeReference(name: "Base")],
            members: [
                Member(name: "held", kind: .property, accessLevel: .internal, type: TypeReference(name: "Other"))
            ],
            location: location)
        return CodeArtifact(
            metadata: .init(
                sourceLanguage: source.hasPrefix("B") ? .init(rawValue: "dialect") : language, filePaths: [fileName]),
            types: [type],
            relationships: [Relationship(kind: .inheritance, source: source, target: "Base")],
            freestandingFunctions: [Member(name: "free\(source)", kind: .method, accessLevel: .internal)])
    }
}

@Suite("Sharded passes", .timeLimit(.minutes(1)))
struct ShardedPassTests {
    /// Helpers get threads of their own, because other tests can occupy every thread of the global queue.
    private let executor = RendezvousShardExecutor(
        ConcurrentShardExecutor(maximumWorkers: 4, startHelper: { Thread.detachNewThread($0) }))

    @Test func everyPassOverTheParsedFilesRunsItsShardsConcurrently() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AcaiShardedPasses-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for file in ["A1.fx", "A2.fx", "B1.fx", "B2.fx", "C1.gx", "C2.gx"] {
            try file.prefix(2).write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
        }
        let service = AnalysisService(
            parsers: [
                ShardFixtureParser(language: .init(rawValue: "first"), fileExtensions: ["fx"]),
                ShardFixtureParser(language: .init(rawValue: "second"), fileExtensions: ["gx"])
            ],
            shardExecutor: executor)

        let artifact = try await service.analyzeProject(at: root, allowedLanguages: [])

        #expect(artifact.types.count == 6)
        let perParser = 2 * ["scoping ids", "disambiguating ids"].count
        let fanOuts = ["parsers", "languages of the .fx files"].count
        let perLanguage = 3 * ["deferred reads", "edge names", "inferred edges", "all edge names"].count
        let project = ["receivers in types", "receivers in functions"].count
        #expect(executor.passes.count == perParser + fanOuts + perLanguage + project)
        #expect(executor.passes.allSatisfy { $0.overlapped })
    }

    @Test func typeMetricsAreMeasuredConcurrently() {
        let types = ["A", "B", "C"].map {
            TypeDeclaration(id: $0, name: $0, qualifiedName: $0, kind: .class, accessLevel: .internal)
        }
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .init(rawValue: "first")), types: types)

        let metrics = artifact.computeMetrics(
            modules: ModuleMap(artifact: artifact), index: ArtifactIndex(types: types), on: executor)

        #expect(metrics.types.map(\.id) == ["A", "B", "C"])
        #expect(executor.passes.map(\.overlapped) == [true])
    }
}
