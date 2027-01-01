import Foundation
import Testing
import AcaiTestSupport
@testable import AcaiCore

@Suite("Fragment store", .timeLimit(.minutes(1)))
struct FragmentStoreTests {

    @discardableResult
    private func analyze(_ source: URL, in fixture: FragmentStoreFixture, byteLimit: Int = .max) async throws
        -> CodeArtifact {
        try await fixture.service.analyzeProject(
            at: source, allowedLanguages: [], reusing: fixture.cache(for: source, byteLimit: byteLimit))
    }

    private func storedAnalysis(_ name: String, in store: FragmentStore) throws -> StoredAnalysis {
        guard case .found(let analysis) = store.lookup(named: name) else {
            throw ValidationError("no analysis named \(name)")
        }
        return analysis
    }

    private func isKnown(_ source: URL, in fixture: FragmentStoreFixture) -> Bool {
        let path = source.standardizedFileURL.resolvingSymlinksInPath().path
        return fixture.store().projectIndex(forSourceAt: path) != nil
    }

    // MARK: - Named analyses

    @Test func aNamedAnalysisIsAssembledWithoutItsSources() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        try fixture.write("content-X", to: "X.gx", modifiedSecondsAgo: 3600)
        let store = fixture.store()
        let artifact = try await fixture.service.storeAnalysis(
            named: "baseline", of: fixture.root, allowedLanguages: [], in: store)
        try FileManager.default.removeItem(at: fixture.root)

        let stored = try storedAnalysis("baseline", in: store)
        #expect(try await fixture.service.artifact(from: stored, in: store) == artifact)
        #expect(artifact.types.count == 4)
        #expect(store.storedNames == ["baseline"])
        #expect(stored.typeCount == 4)
        #expect(stored.fileCount == 4)
        #expect(stored.sourcePath == fixture.sourcePath)
    }

    @Test func storingAnUnchangedAnalysisAgainWritesNothing() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.storeAnalysis(
            named: "baseline", of: fixture.root, allowedLanguages: [], in: fixture.store())

        let activity = FragmentStoreActivity()
        _ = try await fixture.service.storeAnalysis(
            named: "baseline", of: fixture.root, allowedLanguages: [], in: fixture.store(activity: activity))

        #expect(activity.bytesWritten == 0)
    }

    @Test(arguments: ["", ".hidden", "../escape", "a/b", "a\0b"])
    func aNameThatWouldLeaveTheManifestsIsRejected(name: String) async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }

        await #expect(throws: ValidationError.self) {
            _ = try await fixture.service.storeAnalysis(
                named: name, of: fixture.root, allowedLanguages: [], in: fixture.store())
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.storeDirectory.path))
        #expect(fixture.store().lookup(named: name) == .absent)
    }

    @Test func anAnalysisWhoseFragmentsAreMissingNeverReplacesTheEarlierOne() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let store = fixture.store()
        _ = try await fixture.service.storeAnalysis(
            named: "baseline", of: fixture.root, allowedLanguages: [], in: store)
        let earlier = try storedAnalysis("baseline", in: store)

        let language = fixture.parser.language
        let broken = StoredAnalysis(
            of: CodeArtifact(metadata: .init(sourceLanguage: language)),
            from: AnalysisRecipe(
                parts: [.init(language: language, fragments: [ContentDigest(of: "gone")], diagnostics: [])],
                discoveredRoots: [], diagnostics: []),
            sourcePath: fixture.sourcePath, build: store.build)
        #expect(throws: ValidationError.self) { try store.write(broken, named: "baseline") }

        #expect(try storedAnalysis("baseline", in: store) == earlier)
        #expect(try await fixture.service.artifact(from: broken, in: store) == nil)
    }

    @Test(arguments: [("unknown", "fixture"), ("fixture", "unknown")])
    func anAnalysisWithAnUnregisteredLanguageIsRefused(part: String, file: String) async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let store = fixture.store()
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .init(rawValue: file), filePaths: ["A.fx"]))
        let digest = ContentDigest(of: "fragment")
        store.write(artifact, as: digest)
        let stored = StoredAnalysis(
            of: artifact,
            from: AnalysisRecipe(
                parts: [.init(language: .init(rawValue: part), fragments: [digest], diagnostics: [])],
                discoveredRoots: [], diagnostics: []),
            sourcePath: fixture.sourcePath, build: store.build)

        await #expect(throws: UnregisteredLanguageError(languages: [.init(rawValue: "unknown")])) {
            _ = try await fixture.service.artifact(from: stored, in: store)
        }
    }

    @Test func aManifestOfANewerSchemaIsUnreadableAndKeepsItsFragments() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let store = fixture.store()
        _ = try await fixture.service.storeAnalysis(
            named: "future", of: fixture.root, allowedLanguages: [], in: store)
        let url = try store.url(forName: "future")
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["schemaVersion"] = 999
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        #expect(store.lookup(named: "future") == .unreadable(schemaVersion: 999))

        try FileManager.default.removeItem(at: fixture.root)
        try await analyze(fixture.makeSourceTree(named: "other", files: ["Z.fx": "content-Z"]), in: fixture)

        #expect(fixture.fragmentFiles.count == 4)
    }

    @Test func aSourceTreeGivesTheAnalysisUsedLastWhicheverBuildMadeIt() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(build: "older"))
        try age(fixture.root, by: 100, in: fixture)
        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("C.fx"))
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(build: "newer"))

        for build in ["older", "newer"] {
            guard case .found(let stored) = fixture.store(build: build).lookup(sourcePath: fixture.sourcePath) else {
                Issue.record("both builds find the complete analysis")
                continue
            }
            #expect(stored.fileCount == 2)
        }
    }

    // MARK: - Eviction

    @Test func fragmentsOfADeletedSourceTreeAreEvicted() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let gone = try fixture.makeSourceTree(named: "gone", files: ["A.fx": "content-A", "G.fx": "content-G"])
        try await analyze(fixture.root, in: fixture)
        try await analyze(gone, in: fixture)
        #expect(fixture.fragmentFiles.count == 4, "A.fx is the same file in both trees")

        try FileManager.default.removeItem(at: gone)
        try await analyze(fixture.root, in: fixture)
        #expect(isKnown(gone, in: fixture), "an analysis that stores nothing doesn't pay for a clean-up")

        try fixture.write("content-B-edited", to: "B.fx", modifiedSecondsAgo: 60)
        let artifact = try await analyze(fixture.root, in: fixture)

        #expect(!isKnown(gone, in: fixture))
        #expect(fixture.fragmentFiles.count == 3)
        #expect(artifact.types.count == 3)
        let parsed = fixture.parser.parsedCount
        try await analyze(fixture.root, in: fixture)
        #expect(fixture.parser.parsedCount == parsed, "the remaining tree lost none of its fragments")
    }

    @Test func aNamedAnalysisOutlivesItsSourceTreeAndTheSizeLimit() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let artifact = try await fixture.service.storeAnalysis(
            named: "baseline", of: fixture.root, allowedLanguages: [], in: fixture.store(byteLimit: 0))
        #expect(fixture.fragmentFiles.count == 3)

        try FileManager.default.removeItem(at: fixture.root)
        let other = try fixture.makeSourceTree(named: "other", files: ["Z.fx": "content-Z"])
        try await analyze(other, in: fixture, byteLimit: 0)

        #expect(fixture.fragmentFiles.count == 3, "only the named analysis is exempt from the limit")
        let stored = try storedAnalysis("baseline", in: fixture.store())
        #expect(try await fixture.service.artifact(from: stored, in: fixture.store()) == artifact)
    }

    @Test func theLeastRecentlyUsedSourceTreeGoesFirst() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let second = try fixture.makeSourceTree(named: "second", files: ["S.fx": "content-S", "A.fx": "content-A"])
        let third = try fixture.makeSourceTree(named: "third", files: ["T.fx": "content-T"])
        try await analyze(fixture.root, in: fixture)
        try await analyze(second, in: fixture)
        try age(fixture.root, by: 200, in: fixture)
        try age(second, by: 100, in: fixture)
        try await analyze(fixture.root, in: fixture)
        let limit = fixture.fragmentBytes

        try await analyze(third, in: fixture, byteLimit: limit)

        #expect(isKnown(fixture.root, in: fixture), "an unchanged analysis counts as use")
        #expect(!isKnown(second, in: fixture))
        #expect(isKnown(third, in: fixture))
        #expect(fixture.fragmentBytes <= limit)
        #expect(fixture.fragmentFiles.count == 4)
        let parsed = fixture.parser.parsedCount
        try await analyze(fixture.root, in: fixture)
        #expect(fixture.parser.parsedCount == parsed, "a file both trees hold stays with the one that is left")
    }

    private func age(_ source: URL, by seconds: TimeInterval, in fixture: FragmentStoreFixture) throws {
        let path = source.standardizedFileURL.resolvingSymlinksInPath().path
        let store = fixture.store()
        for file in store.files(in: store.projectsDirectory) where ProjectIndex(contentsOf: file)?.sourcePath == path {
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-seconds)], ofItemAtPath: file.path)
        }
    }

    /// An earlier version of a file is kept, so going back to it parses nothing, until space runs out.
    @Test func supersededFragmentsGoBeforeAnySourceTree() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        try await analyze(fixture.root, in: fixture)
        let limit = fixture.fragmentBytes + 20
        try fixture.write("content-b", to: "B.fx", modifiedSecondsAgo: 60)
        try await analyze(fixture.root, in: fixture)
        #expect(fixture.fragmentFiles.count == 4)

        try fixture.write("content-c", to: "C.fx", modifiedSecondsAgo: 60)
        try await analyze(fixture.root, in: fixture, byteLimit: limit)

        #expect(isKnown(fixture.root, in: fixture))
        #expect(fixture.fragmentFiles.count == 3)
    }

    /// An analysis names its fragments only once every file is parsed.
    @Test func fragmentsOfAnAnalysisStillRunningElsewhereStay() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let gone = try fixture.makeSourceTree(named: "gone", files: ["G.fx": "content-G"])
        try await analyze(gone, in: fixture)
        try await analyze(fixture.root, in: fixture)
        let indexes = fixture.store().files(in: fixture.store().projectsDirectory)
        for url in indexes where ProjectIndex(contentsOf: url)?.sourcePath == fixture.sourcePath {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.removeItem(at: gone)

        FragmentEviction(store: fixture.store(unreferencedLifetime: 60)).run()
        #expect(!isKnown(gone, in: fixture))
        #expect(fixture.fragmentFiles.count == 4)

        for fragment in fixture.fragmentFiles.prefix(1) {
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-120)], ofItemAtPath: fragment.path)
        }
        try Data().write(to: try #require(indexes.first))
        FragmentEviction(store: fixture.store(unreferencedLifetime: 60)).run()
        #expect(fixture.fragmentFiles.count == 3, "one that nothing named in time goes")
    }

    @Test func removingAnAppEntryAlsoRemovesItsFragments() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let analyses = AnalysisStore(under: fixture.directory)
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: AnalysisCache(store: analyses, for: fixture.root))
        let store = FragmentStore(beside: analyses)
        #expect(store.projectIndex(forSourceAt: fixture.sourcePath) != nil)

        for fragment in fixture.fragmentFiles(in: store) {
            try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: fragment.path)
        }
        try analyses.removeEntry(forResolvedPath: fixture.sourcePath)

        #expect(store.lookup(sourcePath: fixture.sourcePath) == .absent)
        try await Eventually().waitUntil("the fragments are gone") {
            let stored = (try? FileManager.default.subpathsOfDirectory(atPath: store.directory.path)) ?? []
            return stored.allSatisfy { !$0.hasSuffix(".json") && !$0.hasSuffix(".fragment") }
        }
    }

    // MARK: - Identity

    @Test func aDigestIsStableAndTellsItsPartsApart() {
        #expect(ContentDigest(of: "a", "bc") != ContentDigest(of: "ab", "c"))
        let digest = ContentDigest(of: "Sources/Foo.swift")
        #expect(ContentDigest(hex: digest.hex) == digest)
        #expect(digest.hex == "1623d763e77daa163d3a5e19fa49bec4")
    }

    /// Whether a timestamp is old enough to trust changes with the clock alone, so it can't count as a change.
    @Test func aRecordThatMerelyAgedIsUnchanged() throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let file = fixture.root.appendingPathComponent("A.fx")
        let modified = try #require(file.fileAttributes?.modified)
        let fresh = try #require(SourceFileFingerprint(file: file, now: modified))
        let aged = try #require(SourceFileFingerprint(file: file, now: modified.addingTimeInterval(60)))
        let digest = ContentDigest(of: "A")

        #expect(!fresh.isSettled && aged.isSettled)
        #expect(ProjectIndex.File(fresh, fragment: digest) == ProjectIndex.File(aged, fragment: digest))
        #expect(ProjectIndex.File(aged, fragment: digest) != ProjectIndex.File(aged, fragment: ContentDigest(of: "B")))
        #expect(!ProjectIndex.File(fresh, fragment: digest).matches(aged))
        #expect(ProjectIndex.File(aged, fragment: digest).matches(aged))
    }

    @Test func theRunningBuildIsIdentified() {
        #expect(!ToolBuild.current.identifier.isEmpty)
        let executable = Bundle.main.executableURL
        let build = ToolBuild(toolVersion: "1", executable: executable)
        #expect(build != ToolBuild(toolVersion: "2", executable: executable))
        #expect(build != ToolBuild(toolVersion: "1", executable: nil))
    }
}
