import Foundation
import MCP
import Testing
import AcaiCore
import AcaiLibrary
@testable import AcaiMCP

private final class CountingFixtureParser: CodeParser, @unchecked Sendable {
    let language: CodeArtifact.SourceLanguage
    let fileExtensions: [String]
    var configuration: LanguageConfiguration { LanguageConfiguration() }

    private let lock = NSLock()
    private var count = 0

    init(_ language: CodeArtifact.SourceLanguage = .init(rawValue: "fixture"), fileExtension: String = "fx") {
        self.language = language
        self.fileExtensions = [fileExtension]
    }

    var parsedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func parse(source: String, fileName: String) -> CodeArtifact {
        lock.lock()
        count += 1
        lock.unlock()
        let name = (fileName as NSString).lastPathComponent.replacingOccurrences(of: ".fx", with: "")
        let type = TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: .class, accessLevel: .public,
            location: .init(filePath: fileName, line: 1, column: 1)
        )
        return CodeArtifact(metadata: .init(sourceLanguage: language, filePaths: [fileName]), types: [type])
    }
}

/// Covers the parse-once-per-task contract: a cache hit reuses the snapshot, an edit or `refresh`
/// invalidates it, a missing path is rejected, and a fresh cache instance starts warm from the
/// shared `FragmentStore` instead of re-parsing. Every cache here is built with its own temp-directory
/// store — never `FragmentStore.standard` — so tests never touch the real `~/.acai`.
@Suite("Analysis Snapshot Cache")
struct AnalysisSnapshotCacheTests {

    @Test func reusesSnapshotWhenTreeUnchanged() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            _ = try await cache.artifact(path: dir.path)
            _ = try await cache.artifact(path: dir.path)
            #expect(await cache.analysisCount == 1)
        }
    }

    @Test func refreshForcesReanalysis() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            _ = try await cache.artifact(path: dir.path)
            _ = try await cache.artifact(path: dir.path, refresh: true)
            #expect(await cache.analysisCount == 2)
        }
    }

    /// `refresh` has to reach past the per-file cache too, or a "forced re-parse" would quietly
    /// replay the fragments that cache already holds and there would be no way to get a cold one.
    @Test func refreshReparsesFilesRatherThanReplayingCachedFragments() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            for (name, content) in [("A.fx", "one"), ("B.fx", "two")] {
                let file = dir.appendingPathComponent(name)
                try content.write(to: file, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes(
                    [.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: file.path)
            }
            let parser = CountingFixtureParser()
            let cache = AnalysisSnapshotCache(
                service: AnalysisService(parsers: [parser]), store: MCPTestSupport.freshStore())

            _ = try await cache.artifact(path: dir.path)
            #expect(parser.parsedCount == 2)

            _ = try await cache.artifact(path: dir.path, refresh: true)
            #expect(parser.parsedCount == 4, "a forced re-parse must read both files again, not reuse fragments")
        }
    }

    @Test func editInvalidatesSnapshot() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            let first = try await cache.artifact(path: dir.path)
            #expect(first.flattened().count == 2)

            // Add a third type; the fingerprint changes, so the next call re-parses.
            try "class Extra {}".write(
                to: dir.appendingPathComponent("Extra.swift"), atomically: true, encoding: .utf8)
            let second = try await cache.artifact(path: dir.path)
            #expect(await cache.analysisCount == 2)
            #expect(second.flattened().count == 3)
        }
    }

    @Test func renameInvalidatesSnapshotDespiteSameMtimeAndCount() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            let file = try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            _ = try await cache.artifact(path: dir.path)

            // Rename the file, restoring its original mtime so `latestModification` and `fileCount`
            // are both unchanged — only the path digest can catch the move.
            let mtime = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]
            let renamed = dir.appendingPathComponent("Renamed.swift")
            try FileManager.default.moveItem(at: file, to: renamed)
            try FileManager.default.setAttributes([.modificationDate: mtime as Any], ofItemAtPath: renamed.path)

            _ = try await cache.artifact(path: dir.path)
            #expect(await cache.analysisCount == 2)
        }
    }

    @Test func buildOutputAnyLanguageExcludesKeepsTheSnapshot() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            _ = try await cache.artifact(path: dir.path)

            let output = dir.appendingPathComponent("target", isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try "built".write(to: output.appendingPathComponent("out.txt"), atomically: true, encoding: .utf8)

            _ = try await cache.artifact(path: dir.path)
            #expect(await cache.analysisCount == 1)
        }
    }

    @Test(arguments: ["out/Core", "target"])
    func anEditInATargetNamedLikeBuildOutputIsNoticed(targetPath: String) async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            let target = dir.appendingPathComponent(targetPath, isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try write(Self.manifest(targetPath: targetPath), to: "Package.swift", in: dir)
            try "class First {}".write(
                to: target.appendingPathComponent("First.swift"), atomically: true, encoding: .utf8)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            _ = try await cache.artifact(path: dir.path)

            try "class Second {}".write(
                to: target.appendingPathComponent("Second.swift"), atomically: true, encoding: .utf8)
            #expect(try await cache.artifact(path: dir.path).types.contains { $0.name == "Second" })
        }
    }

    @Test func aGitignoredXcodeProjectThatAddsSourcesIsNoticed() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try write(Self.manifest(targetPath: "Core"), to: "Package.swift", in: dir)
            try write("class Core {}", to: "Core/Core.swift", in: dir)
            try write("class Screen {}", to: "App/Screen.swift", in: dir)
            try write("*.xcodeproj\n", to: ".gitignore", in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            #expect(try await cache.artifact(path: dir.path).types.map(\.name) == ["Core"])

            try write("generated", to: "App/App.xcodeproj/project.pbxproj", in: dir)
            #expect(try await cache.artifact(path: dir.path).types.contains { $0.name == "Screen" })
        }
    }

    private func write(_ contents: String, to path: String, in directory: URL) throws {
        let file = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file, atomically: true, encoding: .utf8)
    }

    private static func manifest(targetPath: String) -> String {
        """
        import PackageDescription
        let package = Package(name: "P", targets: [.target(name: "Core", path: "\(targetPath)")])
        """
    }

    @Test(arguments: [
        ("src/native/out/Core/Second.swift", "class Second {}"),
        ("src/native/Package.swift", manifest(targetPath: "Moved"))
    ])
    func aLanguageFilterNoticesAChangeInsideAnotherLanguagesSources(path: String, contents: String) async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try write("Package.swift\n", to: ".gitignore", in: dir)
            try write("{}", to: "package.json", in: dir)
            try write("export class Page {}", to: "src/page.ts", in: dir)
            try write(Self.manifest(targetPath: "out/Core"), to: "src/native/Package.swift", in: dir)
            try write("class First {}", to: "src/native/out/Core/First.swift", in: dir)
            try write("class Second {}", to: "src/native/Moved/Second.swift", in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            let before = try await cache.artifact(path: dir.path, languageNames: ["swift"])
            #expect(before.types.map(\.name) == ["First"])

            try write(contents, to: path, in: dir)
            let after = try await cache.artifact(path: dir.path, languageNames: ["swift"])
            #expect(after.types.contains { $0.name == "Second" })
        }
    }

    @Test(arguments: [("Sub", "Core/Sub/Inner.swift"), ("Inner.swift", "Core/Inner.swift")])
    func anEditBehindAnIgnoredLinkIntoATargetIsNoticed(linked: String, edited: String) async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try write("0links/\n", to: ".gitignore", in: dir)
            try write(Self.manifest(targetPath: "Core"), to: "Package.swift", in: dir)
            try write("class First {}", to: edited, in: dir)
            let links = dir.appendingPathComponent("0links", isDirectory: true)
            try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                atPath: links.appendingPathComponent(linked).path, withDestinationPath: "../Core/\(linked)")
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            #expect(try await cache.artifact(path: dir.path).types.map(\.name) == ["First"])

            try write("class Renamed {}", to: edited, in: dir)
            #expect(try await cache.artifact(path: dir.path).types.map(\.name) == ["Renamed"])
        }
    }

    @Test func snapshotsOfAnUnchangedTreeAreKeptForEveryFilter() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try write("{}", to: "package.json", in: dir)
            try write("export class Page {}", to: "src/page.ts", in: dir)
            try write(Self.manifest(targetPath: "out/Core"), to: "src/native/Package.swift", in: dir)
            try write("class First {}", to: "src/native/out/Core/First.swift", in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            for languages in [[], ["swift"], [], ["swift"]] {
                _ = try await cache.artifact(path: dir.path, languageNames: languages)
            }
            #expect(await cache.analysisCount == 2)
        }
    }

    private func rejection(of path: String, languages: [String] = []) async -> String {
        let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
        let error = await #expect(throws: MCPError.self) {
            _ = try await cache.artifact(path: path, languageNames: languages)
        }
        guard case .invalidParams(let detail) = error else { return "" }
        return detail ?? ""
    }

    @Test(arguments: [([String](), "Point 'path'"), (["kotlin"], "Change 'languages'")])
    func aDirectoryWithoutSourcesIsExplainedInToolTerms(languages: [String], hint: String) async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            let message = await rejection(of: dir.path, languages: languages)
            #expect(message.contains(hint))
            #expect(!message.contains("--language"))
        }
    }

    @Test func jsonBaselineInAnUnknownLanguageIsRefusedByName() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            let file = dir.appendingPathComponent("baseline.json")
            try JSONEncoder().encode(CodeArtifact(metadata: .init(sourceLanguage: .init(rawValue: "cobol"))))
                .write(to: file)
            #expect(await rejection(of: file.path).contains("cobol"))
        }
    }

    @Test func missingPathThrows() async {
        let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
        await #expect(throws: (any Error).self) {
            _ = try await cache.artifact(path: "/no/such/path-\(UUID().uuidString)")
        }
    }

    /// A `.json` baseline whose `schemaVersion` is newer than this build understands names both the
    /// found and expected versions, rather than being misread or failing some unrelated way downstream.
    @Test func jsonBaselineFromANewerSchemaVersionNamesBothVersions() async throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(artifact)) as? [String: Any]
        )
        json["schemaVersion"] = 999
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("future-schema-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
        var thrown: Error?
        do {
            _ = try await cache.artifact(path: url.path)
        } catch {
            thrown = error
        }
        let message = String(describing: try #require(thrown))
        #expect(message.contains("999"))
        #expect(message.contains("\(CodeArtifact.currentSchemaVersion)"))
    }

    @Test func fingerprintChangesOnRenameWithPreservedMtime() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AcaiMCP-rename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = try MCPTestSupport.writeSampleSwiftSource(in: dir)
        // Whole seconds survive being written back on every filesystem.
        let modified = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        let before = AnalysisService.standard.sourceTreeFingerprint(of: dir, allowedLanguages: [])

        let renamed = dir.appendingPathComponent("Renamed.swift")
        try FileManager.default.moveItem(at: file, to: renamed)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: renamed.path)

        let after = AnalysisService.standard.sourceTreeFingerprint(of: dir, allowedLanguages: [])
        #expect(after != before)
    }

    @Test func fingerprintChangesWithContentAndCount() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AcaiMCP-sig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try MCPTestSupport.writeSampleSwiftSource(in: dir)
        let before = AnalysisService.standard.sourceTreeFingerprint(of: dir, allowedLanguages: [])
        #expect(AnalysisService.standard.sourceTreeFingerprint(of: dir, allowedLanguages: []) == before)

        try "class Extra {}".write(
            to: dir.appendingPathComponent("Extra.swift"), atomically: true, encoding: .utf8)
        #expect(AnalysisService.standard.sourceTreeFingerprint(of: dir, allowedLanguages: []) != before)
    }

    // MARK: - Shared store

    @Test func aLaterSessionAssemblesWithoutParsing() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try "one".write(to: dir.appendingPathComponent("A.fx"), atomically: true, encoding: .utf8)
            let store = MCPTestSupport.freshStore()
            let parser = CountingFixtureParser()
            let service = AnalysisService(parsers: [parser])

            let first = try await AnalysisSnapshotCache(service: service, store: store).artifact(path: dir.path)
            let second = try await AnalysisSnapshotCache(service: service, store: store).artifact(path: dir.path)

            #expect(parser.parsedCount == 1)
            #expect(second == first)
        }
    }

    // MARK: - Language filter

    /// Within one session and across two, in both orders.
    @Test(arguments: [true, false], [true, false])
    func eachLanguageFilterGetsItsOwnFiles(filteredFirst: Bool, sameSession: Bool) async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            for name in ["A.swift", "B.swift", "C.kt"] {
                try "source".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let service = AnalysisService(parsers: [
                CountingFixtureParser(.swift, fileExtension: "swift"),
                CountingFixtureParser(.kotlin, fileExtension: "kt")
            ])
            let store = MCPTestSupport.freshStore()
            var cache = AnalysisSnapshotCache(service: service, store: store)

            for languages in filteredFirst ? [["swift"], []] : [[], ["swift"]] {
                let artifact = try await cache.artifact(path: dir.path, languageNames: languages)
                #expect(artifact.metadata.filePaths.count == (languages.isEmpty ? 3 : 2))
                if !sameSession {
                    cache = AnalysisSnapshotCache(service: service, store: store)
                }
            }
        }
    }

    @Test func anEditInvalidatesTheSnapshotOfEveryFilter() async throws {
        try await MCPTestSupport.withTempDirectory { dir in
            try MCPTestSupport.writeSampleSwiftSource(in: dir)
            let cache = AnalysisSnapshotCache(store: MCPTestSupport.freshStore())
            for languages in [[], ["swift"], ["Swift", "swift"]] {
                _ = try await cache.artifact(path: dir.path, languageNames: languages)
            }
            #expect(await cache.analysisCount == 2, "a filter's spelling makes no difference")

            try "class Extra {}".write(
                to: dir.appendingPathComponent("Extra.swift"), atomically: true, encoding: .utf8)
            let edited = try await cache.artifact(path: dir.path)
            #expect(edited.flattened().count == 3)
            #expect(await cache.snapshotCount == 1, "no outdated snapshot is kept in memory")
            let filtered = try await cache.artifact(path: dir.path, languageNames: ["swift"])
            #expect(filtered.flattened().count == 3)
        }
    }
}
