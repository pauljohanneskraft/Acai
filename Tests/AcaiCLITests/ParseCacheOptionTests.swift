import ArgumentParser
import Foundation
import Testing
import AcaiCore
import AcaiLibrary
#if os(macOS)
import AcaiRender
#endif
import AcaiTestSupport
@testable import AcaiCLI

private struct CountingSwiftParser: CodeParser {
    private let parser = SwiftCodeParser()
    let parsedFiles = Locked<[String]>([])

    var language: CodeArtifact.SourceLanguage { parser.language }
    var fileExtensions: [String] { parser.fileExtensions }
    var configuration: LanguageConfiguration { parser.configuration }

    func parse(source: String, fileName: String) -> CodeArtifact {
        parsedFiles.withValue { $0.append(fileName) }
        return parser.parse(source: source, fileName: fileName)
    }
}

@Suite("CLI: --cache", .timeLimit(.minutes(2)))
struct ParseCacheOptionTests {

    /// A source tree next to a store of its own.
    private struct Fixture {
        let source: URL
        let store: FragmentStore
        let parser = CountingSwiftParser()

        init(in directory: URL) throws {
            source = directory.appendingPathComponent("source", isDirectory: true)
            store = FragmentStore(directory: directory.appendingPathComponent("store", isDirectory: true))
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            for name in ["First", "Second", "Third"] { try write("struct \(name) {}", to: name) }
        }

        func write(_ content: String, to name: String) throws {
            try content.write(
                to: source.appendingPathComponent("\(name).swift"), atomically: true, encoding: .utf8)
        }

        func analyze(caching: Bool) async throws -> (artifact: CodeArtifact, parsedFiles: [String]) {
            parser.parsedFiles.value = []
            let artifact = try await ArtifactRequest(
                source: source.path, language: [], store: caching ? store : nil,
                service: AnalysisService(parsers: [parser])
            ).resolve()
            return (artifact, parser.parsedFiles.value.sorted())
        }
    }

    @Test func onlyChangedFilesAreParsedAgain() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let fixture = try Fixture(in: directory)
            let cold = try await fixture.analyze(caching: true)
            #expect(cold.parsedFiles == ["First.swift", "Second.swift", "Third.swift"])

            let warm = try await fixture.analyze(caching: true)
            #expect(warm.parsedFiles.isEmpty)
            #expect(warm.artifact == cold.artifact)

            try fixture.write("struct Renamed {}", to: "Second")
            let edited = try await fixture.analyze(caching: true)
            #expect(edited.parsedFiles == ["Second.swift"])
            #expect(edited.artifact.types.map(\.name).sorted() == ["First", "Renamed", "Third"])
        }
    }

    @Test func aRunWithoutTheCacheReadsNoStore() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let fixture = try Fixture(in: directory)
            _ = try await fixture.analyze(caching: true)
            #expect(try await fixture.analyze(caching: false).parsedFiles.count == 3)
        }
    }

    // MARK: - Commands

    private static let commands: [[String]] = {
        var commands = [
            ["analyze"], ["metrics"], ["quality", "--explore"], ["rules"], ["inspect"], ["inspect", "--enums"],
            ["callgraph"], ["dependents", "Repository"], ["diagram"]
        ]
        #if os(macOS)
        commands.append(["hotspots"])
        #endif
        return commands
    }()

    private func run(_ arguments: [String]) async throws {
        var command = try #require(try AcaiCommand.parseAsRoot(arguments) as? any AsyncParsableCommand)
        try await command.run()
    }

    private func standardStoreHolds(_ source: URL) -> Bool {
        FragmentStore.standard.lookup(sourcePath: source.resolvingSymlinksInPath().path) != .absent
    }

    private func makeSource(named name: String, in directory: URL) throws -> URL {
        let source = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try CLITestSupport.writeSampleSwiftSource(in: source)
        #if os(macOS)
        let repository = GitRepositoryFixture(directory: source)
        try repository.initialize()
        try repository.commitAll("add sources")
        #endif
        return source
    }

    @Test(arguments: commands)
    func aCommandUsesTheSharedStoreOnlyWithTheFlag(_ command: [String]) async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let source = try makeSource(named: "source", in: directory)
            let arguments = command + ["--source", source.path, "--output", directory.path + "/report"]

            try await run(arguments)
            #expect(!standardStoreHolds(source))

            try await run(arguments + ["--cache"])
            #expect(standardStoreHolds(source))
        }
    }

    @Test func diffUsesTheSharedStoreForBothSidesOnlyWithTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let sources = try ["old", "new"].map { try makeSource(named: $0, in: directory) }
            let arguments = [
                "diff", "--source-old", sources[0].path, "--source-new", sources[1].path,
                "--output", directory.path + "/report"
            ]

            try await run(arguments)
            #expect(sources.map(standardStoreHolds) == [false, false])

            try await run(arguments + ["--cache"])
            #expect(sources.map(standardStoreHolds) == [true, true])
        }
    }

    #if os(macOS)
    @Test func imageUsesTheSharedStoreForBothSidesOnlyWithTheFlag() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let sources = try ["old", "new"].map { try makeSource(named: $0, in: directory) }
            let arguments = [
                "image", "--source-old", sources[0].path, "--source", sources[1].path,
                "--output", directory.path + "/report.png"
            ]

            for (flags, expected) in [([], false), (["--cache"], true)] {
                do {
                    try await run(arguments + flags)
                } catch is DiagramImageRenderError {
                    // A machine without a window server can't render, but both sides are analyzed before that.
                }
                #expect(sources.map(standardStoreHolds) == [expected, expected])
            }
        }
    }
    #endif
}
