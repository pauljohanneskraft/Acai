import ArgumentParser
import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiCLI

/// `--from` takes a name or a directory, so both are read through `StoredArtifactReference`, as every command does.
@Suite("`acai store` under ACAI_HOME", .timeLimit(.minutes(2)))
struct StoreUnderAcaiHomeTests {
    private let store = FragmentStore.standard

    private func withSource(_ body: (_ source: URL, _ name: String) async throws -> Void) async throws {
        try await CLITestSupport.withTempDirectory { directory in
            try CLITestSupport.writeSampleSwiftSource(in: directory)
            let name = "acai-home-\(UUID().uuidString)"
            defer {
                if let manifest = try? store.url(forName: name) { try? FileManager.default.removeItem(at: manifest) }
            }
            try await body(directory, name)
        }
    }

    private func runStore(_ arguments: [String]) async throws {
        let root = try AcaiCommand.parseAsRoot(["store"] + arguments)
        var command = try #require(root as? AcaiCommand.Store)
        try await command.run()
    }

    private func writeKotlinFile(in directory: URL) throws {
        try "class Extra".write(to: directory.appendingPathComponent("Extra.kt"), atomically: true, encoding: .utf8)
    }

    private func thrownMessage(loading value: String) async -> String {
        do {
            _ = try await StoredArtifactReference(value: value).load()
            return ""
        } catch {
            return String(describing: error)
        }
    }

    @Test func storeWritesUnderTheRedirectedHome() async throws {
        try await withSource { source, name in
            try await runStore([name, source.path])

            let manifest = try store.url(forName: name)
            #expect(FileManager.default.fileExists(atPath: manifest.path))
            #expect(manifest.path.hasPrefix(TemporaryAcaiHome.current.directory.path))
            #expect(!manifest.path.hasPrefix(AcaiConstants.standard.defaultBaseDirectory.path))
        }
    }

    @Test func aStoredNameAndItsDirectoryBothGiveTheAnalysisBack() async throws {
        try await withSource { source, name in
            let expected = try await ArtifactRequest(source: source.path, language: []).resolve()
            try await runStore([name, source.path])
            try writeKotlinFile(in: source)

            #expect(try await StoredArtifactReference(value: name).load() == expected)
            #expect(
                try await StoredArtifactReference(value: source.path).load() == expected,
                "read as stored, not as it is now"
            )
        }
    }

    @Test func aRequestAnalysesOnlyItsLanguages() async throws {
        try await withSource { source, _ in
            try writeKotlinFile(in: source)
            let language = try #require(LanguageOption(argument: "kotlin"))
            let artifact = try await ArtifactRequest(source: source.path, language: [language]).resolve()
            #expect(artifact.metadata.filePaths.map { ($0 as NSString).lastPathComponent } == ["Extra.kt"])
        }
    }

    @Test func aFilteredAnalysisIsReachableByNameButNotAsTheDirectorysOwn() async throws {
        try await withSource { source, name in
            try writeKotlinFile(in: source)
            try await runStore([name, source.path, "--language", "swift"])

            #expect(try await StoredArtifactReference(value: name).load().metadata.filePaths.count == 1)
            #expect(await thrownMessage(loading: source.path).contains("limited to some languages or files"))

            try await runStore([name, source.path])
            #expect(try await StoredArtifactReference(value: source.path).load().metadata.filePaths.count == 2)
        }
    }

    @Test func aFolderNamedLikeAStoredAnalysisWinsOnlyWithItsOwn() async throws {
        try await withSource { source, name in
            let folder = URL(fileURLWithPath: name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            try await runStore([name, source.path])
            #expect(try await StoredArtifactReference(value: name).load().metadata.filePaths.count == 1)

            let other = "\(name)-folder"
            defer { try? FileManager.default.removeItem(at: store.url(forName: other)) }
            try CLITestSupport.writeSampleSwiftSource(in: folder)
            try writeKotlinFile(in: folder)
            try await runStore([other, folder.path])
            #expect(try await StoredArtifactReference(value: name).load().metadata.filePaths.count == 2)
        }
    }

    @Test func aDirectoryNothingStoredSaysSo() async throws {
        try await withSource { source, _ in
            #expect(await thrownMessage(loading: source.path).contains("No stored analysis found"))
        }
    }

    @Test(arguments: ["{", #"{"schemaVersion": 999}"#])
    func anUnreadableStoredAnalysisSaysHowToReplaceIt(contents: String) async throws {
        try await withSource { source, name in
            try await runStore([name, source.path])
            try Data(contents.utf8).write(to: store.url(forName: name))

            let message = await thrownMessage(loading: name)
            #expect(message.contains("different Açaí version"))
            let reportedVersion = message.firstMatch(of: /schema version (\d+)/)?.1
            #expect(reportedVersion == (contents.contains("999") ? "999" : nil))
        }
    }

    @Test func aStoredAnalysisWithAnUnknownLanguageIsRefusedByName() async throws {
        try await withSource { source, name in
            try writeKotlinFile(in: source)
            try await runStore([name, source.path])
            let manifest = try store.url(forName: name)
            try String(contentsOf: manifest, encoding: .utf8)
                .replacingOccurrences(of: #""language":"kotlin""#, with: #""language":"cobol""#)
                .write(to: manifest, atomically: true, encoding: .utf8)

            let message = await thrownMessage(loading: name)
            #expect(message.contains("can't be used"))
            #expect(message.contains("cobol"))
        }
    }

    // MARK: - acai list

    @Test func listReadsTheManifests() async throws {
        try await withSource { source, name in
            try await runStore([name, source.path])
            let resolved = source.standardizedFileURL.resolvingSymlinksInPath().path

            let row = try #require(AcaiCommand.List().lines(for: store).first { $0.hasPrefix(name) })
            #expect(row.contains("swift"))
            #expect(row.split(separator: " ").suffix(3) == ["2", "1", Substring(resolved)])

            try Data("{".utf8).write(to: store.url(forName: name))
            let damaged = try #require(AcaiCommand.List().lines(for: store).first { $0.hasPrefix(name) })
            #expect(damaged.contains("(error reading)"))
        }
    }

    @Test func listOfAnEmptyStoreSaysSo() {
        let empty = FragmentStore(directory: TemporaryAcaiHome.current.directory.appendingPathComponent("nothing"))
        #expect(AcaiCommand.List().lines(for: empty) == ["No stored analyses found."])
    }
}
