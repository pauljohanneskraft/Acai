import Foundation
import Testing
@testable import AcaiCore

/// A `CodeParser` that counts every `parse` call and derives its one declared type's name from the
/// file's own content — so a test can tell a cached fragment from a freshly reparsed one just by
/// reading the artifact, not only by the call count.
final class FragmentCountingParser: CodeParser, @unchecked Sendable {
    let language: CodeArtifact.SourceLanguage
    let fileExtensions: [String]
    var configuration: LanguageConfiguration { LanguageConfiguration() }

    init(language: String = "fixture", fileExtension: String = "fx") {
        self.language = CodeArtifact.SourceLanguage(rawValue: language)
        self.fileExtensions = [fileExtension]
    }

    private let lock = NSLock()
    private var count = 0

    var parsedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func parse(source: String, fileName: String) -> CodeArtifact {
        lock.lock()
        count += 1
        lock.unlock()
        let base = ((fileName as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = "\(base)_\(source)"
        let type = TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: .class, accessLevel: .public,
            location: .init(filePath: fileName, line: 1, column: 1)
        )
        return CodeArtifact(metadata: .init(sourceLanguage: language, filePaths: [fileName]), types: [type])
    }
}

@Suite("Analyses over the fragment store", .timeLimit(.minutes(1)))
struct AnalysisServiceFileCacheTests {

    @Test func unchangedFilesAreNotReparsedAfterOneFileChanges() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let service = fixture.service

        _ = try await service.analyzeProject(at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        #expect(fixture.parser.parsedCount == 3)

        try fixture.write("content-B-edited", to: "B.fx", modifiedSecondsAgo: 60)
        let activity = FragmentStoreActivity()
        let second = try await service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(activity: activity))

        #expect(fixture.parser.parsedCount == 4, "exactly one file changed, so exactly one more parse call is expected")
        #expect(activity.fragmentsEncoded == 1)
        #expect(Set(second.types.map(\.name)) == ["A_content-A", "B_content-B-edited", "C_content-C"])
        #expect(second == (try await service.analyzeProject(at: fixture.root, allowedLanguages: [])))
    }

    @Test func aMissDecodesNothing() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        let other = try fixture.makeSourceTree(named: "other", files: ["Z.fx": "content-Z"])

        let activity = FragmentStoreActivity()
        _ = try await fixture.service.analyzeProject(
            at: other, allowedLanguages: [], reusing: fixture.cache(for: other, activity: activity))

        #expect(activity.fragmentsDecoded == 0)
        #expect(activity.fragmentsEncoded == 1)
    }

    /// `ages` covers files still too fresh for their timestamp to be trusted, which must not cause a write either.
    @Test(arguments: [3600, -3600] as [TimeInterval])
    func anUnchangedRerunWritesNothing(age: TimeInterval) async throws {
        let fixture = try FragmentStoreFixture(modifiedSecondsAgo: age)
        defer { fixture.remove() }
        let first = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        let activity = FragmentStoreActivity()
        let second = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(activity: activity))

        #expect(activity.bytesWritten == 0)
        #expect(activity.fragmentsDecoded == 3)
        #expect(fixture.parser.parsedCount == 3)
        #expect(second == first)
    }

    /// On a second-granular filesystem a same-size rewrite within that second keeps `(modified, size)`.
    /// The date lies ahead so that a slow machine can't make the file look settled.
    @Test func aJustWrittenFileIsRecognizedByItsContent() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let modified = Date().addingTimeInterval(3600)
        try fixture.write("content-1", to: "D.fx", modified: modified)
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        try fixture.write("content-2", to: "D.fx", modified: modified)
        let second = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        #expect(second.types.contains { $0.name == "D_content-2" })
        #expect(!second.types.contains { $0.name == "D_content-1" })
    }

    @Test func aTouchedFileWithTheSameContentIsNotReparsed() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        try fixture.write("content-A", to: "A.fx", modifiedSecondsAgo: 60)
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        #expect(fixture.parser.parsedCount == 3)
    }

    @Test func aRemovedFileLeavesTheIndex() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        try FileManager.default.removeItem(at: fixture.root.appendingPathComponent("C.fx"))

        let second = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        #expect(fixture.parser.parsedCount == 3)
        #expect(Set(second.types.map(\.name)) == ["A_content-A", "B_content-B"])
        let index = try #require(fixture.store().projectIndex(forSourceAt: fixture.sourcePath))
        #expect(index.files["fixture"]?.keys.sorted() == ["A.fx", "B.fx"])
    }

    @Test func fragmentsOfOneBuildMissUnderAnother() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(build: "one"))

        let activity = FragmentStoreActivity()
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(build: "two", activity: activity))
        #expect(fixture.parser.parsedCount == 6)
        #expect(activity.fragmentsDecoded == 0)

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache(build: "one"))
        #expect(fixture.parser.parsedCount == 6, "the first build's own fragments are still there")
    }

    @Test func aDamagedFragmentIsParsedAgainAndRepaired() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        let first = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        let damaged = try #require(fixture.fragmentFiles.first)
        try Data("{".utf8).write(to: damaged)

        let second = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        #expect(second == first)
        #expect(fixture.parser.parsedCount == 4)

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        #expect(fixture.parser.parsedCount == 4)
    }

    @Test func reparsingReadsNoFragmentButStoresTheResult() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        try fixture.write("content-B-edited", to: "B.fx", modifiedSecondsAgo: 60)

        let activity = FragmentStoreActivity()
        let reparsed = AnalysisCache(store: fixture.store(activity: activity), for: fixture.root, reparsing: true)
        _ = try await fixture.service.analyzeProject(at: fixture.root, allowedLanguages: [], reusing: reparsed)
        #expect(fixture.parser.parsedCount == 6)
        #expect(activity.fragmentsDecoded == 0)
        #expect(activity.fragmentsEncoded == 1, "the unchanged files' fragments are already stored")

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        #expect(fixture.parser.parsedCount == 6)
    }

    /// The guarantee the ephemeral-tree callers rely on: analyzing a directory nothing will revisit
    /// (a git revision extracted to a temporary folder) must not leave anything behind for it.
    @Test func aDisabledCacheNeitherReadsNorWritesAnything() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }

        _ = try await fixture.service.analyzeProject(at: fixture.root, allowedLanguages: [], reusing: .disabled)
        _ = try await fixture.service.analyzeProject(at: fixture.root, allowedLanguages: [], reusing: .disabled)

        #expect(fixture.parser.parsedCount == 6, "nothing is reused between two uncached analyses")
        #expect(!FileManager.default.fileExists(atPath: fixture.storeDirectory.path))
        #expect(AnalysisCache.disabled.openProject() == nil)
    }

    @Test func aStoredFileOverTheSizeCeilingIsSkippedRatherThanReplayed() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        let capped = try await AnalysisService(parsers: [fixture.parser], maximumSourceFileBytes: 1)
            .analyzeProject(at: fixture.root, allowedLanguages: [], reusing: fixture.cache())

        #expect(capped.types.isEmpty)
        #expect(capped.metadata.parseDiagnostics.filter { $0.kind == .skipped }.count == 3)
    }

    // MARK: - Filters

    @Test(arguments: [true, false])
    func aLanguageFilterNeverLeaksIntoTheNextAnalysis(filteredFirst: Bool) async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        try fixture.write("content-X", to: "X.gx", modifiedSecondsAgo: 3600)
        let filters: [[CodeArtifact.SourceLanguage]] = filteredFirst ? [[fixture.parser.language], []]
            : [[], [fixture.parser.language]]

        for filter in filters {
            let stored = try await fixture.service.analyzeProject(
                at: fixture.root, allowedLanguages: filter, reusing: fixture.cache())
            #expect(stored == (try await fixture.service.analyzeProject(at: fixture.root, allowedLanguages: filter)))
            #expect(stored.metadata.filePaths.count == (filter.isEmpty ? 4 : 3))
        }
        let index = try #require(fixture.store().projectIndex(forSourceAt: fixture.sourcePath))
        #expect(index.files.values.reduce(0) { $0 + $1.count } == 4)
        #expect(index.completeAnalysis?.fileCount == 4)
    }

    @Test func aPartialAnalysisIsNeverStoredAsTheSourceTreesOwn() async throws {
        let fixture = try FragmentStoreFixture()
        defer { fixture.remove() }
        try fixture.write("content-X", to: "X.gx", modifiedSecondsAgo: 3600)
        #expect(fixture.store().lookup(sourcePath: fixture.sourcePath) == .absent)

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [fixture.parser.language], reusing: fixture.cache())
        #expect(fixture.store().lookup(sourcePath: fixture.sourcePath) == .partial)

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache()) { $0 != "A.fx" }
        #expect(fixture.store().lookup(sourcePath: fixture.sourcePath) == .partial)

        _ = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], respectingGitignore: false, reusing: fixture.cache())
        #expect(fixture.store().lookup(sourcePath: fixture.sourcePath) == .partial)

        let complete = try await fixture.service.analyzeProject(
            at: fixture.root, allowedLanguages: [], reusing: fixture.cache())
        guard case .found(let stored) = fixture.store(build: "another").lookup(sourcePath: fixture.sourcePath) else {
            Issue.record("another build finds the complete analysis by its path")
            return
        }
        #expect(try await fixture.service.artifact(from: stored, in: fixture.store()) == complete)
    }
}
