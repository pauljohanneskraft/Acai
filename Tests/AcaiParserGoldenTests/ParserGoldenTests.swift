import Foundation
import Testing
import AcaiCore
import AcaiLibrary

/// Characterization tests: each fixture's whole encoded `CodeArtifact` is pinned to a checked-in
/// golden, so a restructuring of the extraction layer has to reproduce output exactly rather than
/// only satisfy the assertions the per-language suites happen to make.
///
/// A drift here is not a reason to re-record. Read the diff: either it is a regression, or it is a
/// deliberate behaviour change that belongs in its own commit with the golden update beside it.
@Suite("Parser output goldens")
struct ParserGoldenTests {

    static let fixtures: [ParserGoldenCorpus.Fixture] = [
        .init(parser: SwiftCodeParser(), fileName: "Shop.swift", covers: .types),
        .init(parser: SwiftCodeParser(), fileName: "Members.swift", covers: .members),
        .init(parser: SwiftCodeParser(), fileName: "Edges.swift", covers: .edgeCases),
        .init(parser: KotlinCodeParser(), fileName: "shop.kt", covers: .types),
        .init(parser: KotlinCodeParser(), fileName: "members.kt", covers: .members),
        .init(parser: KotlinCodeParser(), fileName: "edges.kt", covers: .edgeCases),
        .init(parser: KotlinCodeParser(), fileName: "release.kts", covers: .members),
        .init(parser: JavaCodeParser(), fileName: "Shop.java", covers: .types),
        .init(parser: JavaCodeParser(), fileName: "Members.java", covers: .members),
        .init(parser: JavaCodeParser(), fileName: "Edges.java", covers: .edgeCases),
        .init(parser: JSCodeParser(), fileName: "shop.ts", covers: .types),
        .init(parser: JSCodeParser(), fileName: "members.ts", covers: .members),
        .init(parser: JSCodeParser(), fileName: "edges.ts", covers: .edgeCases),
        .init(parser: JSCodeParser(), fileName: "storefront.tsx", covers: .members),
        .init(parser: JSCodeParser(isTypeScript: false), fileName: "shop.js", covers: .types),
        .init(parser: JSCodeParser(isTypeScript: false), fileName: "members.js", covers: .members),
        .init(parser: JSCodeParser(isTypeScript: false), fileName: "edges.js", covers: .edgeCases),
        .init(parser: JSCodeParser(isTypeScript: false), fileName: "storefront.jsx", covers: .members),
        .init(parser: DartCodeParser(), fileName: "shop.dart", covers: .types),
        .init(parser: DartCodeParser(), fileName: "globals.dart", covers: .members),
        .init(parser: DartCodeParser(), fileName: "members.dart", covers: .members),
        .init(parser: DartCodeParser(), fileName: "types.dart", covers: .types, .edgeCases),
        .init(parser: PythonCodeParser(), fileName: "classes.py", covers: .types, .edgeCases),
        .init(parser: PythonCodeParser(), fileName: "annotations.py", covers: .edgeCases),
        .init(parser: PythonCodeParser(), fileName: "bodies.py", covers: .members),
        .init(parser: PythonCodeParser(), fileName: "module.py", covers: .members),
        .init(parser: CCodeParser(), fileName: "shop.c", covers: .types),
        .init(parser: CCodeParser(), fileName: "members.c", covers: .members),
        .init(parser: CCodeParser(), fileName: "edges.c", covers: .edgeCases),
        .init(parser: CCodeParser(), fileName: "ledger.h", covers: .types),
        .init(parser: CCodeParser(), fileName: "codec.h", covers: .types),
        .init(parser: CCodeParser(), fileName: "canvas.h", covers: .types, .edgeCases),
        .init(parser: CppCodeParser(), fileName: "shop.cpp", covers: .types),
        .init(parser: CppCodeParser(), fileName: "members.cpp", covers: .members),
        .init(parser: CppCodeParser(), fileName: "edges.cpp", covers: .edgeCases)
    ]

    @Test("parsed artifact matches its checked-in golden", arguments: fixtures)
    func matchesGolden(fixture: ParserGoldenCorpus.Fixture) throws {
        let corpus = ParserGoldenCorpus()
        let snapshot = try CodeArtifactSnapshot(artifact: try corpus.artifact(of: fixture)).json()

        guard !corpus.isRecording else {
            try corpus.record(snapshot, for: fixture)
            return
        }

        #expect(
            snapshot == (try corpus.golden(of: fixture)),
            """
            \(fixture.fileName) parsed differently than its golden.
            Read the diff before re-recording — see this suite's documentation.
            """
        )
    }

    /// A golden of an empty artifact would pass the comparison above while proving nothing.
    @Test("every fixture actually produces declarations", arguments: fixtures)
    func fixtureIsNotVacuous(fixture: ParserGoldenCorpus.Fixture) throws {
        let corpus = ParserGoldenCorpus()
        let artifact = fixture.parser.parse(
            source: try corpus.source(of: fixture), fileName: fixture.fileName
        )
        #expect(!artifact.types.isEmpty, "\(fixture.fileName) produced no types")
        #expect(
            artifact.types.contains { !$0.members.isEmpty },
            "\(fixture.fileName) produced no members"
        )
    }

    /// Diagnostics are part of the golden, so without this a fixture that fails to parse would pin the failure.
    @Test("every fixture parses without diagnostics", arguments: fixtures)
    func fixtureParsesCleanly(fixture: ParserGoldenCorpus.Fixture) throws {
        let diagnostics = try ParserGoldenCorpus().artifact(of: fixture).metadata.parseDiagnostics
        #expect(diagnostics.isEmpty, "\(fixture.fileName): \(diagnostics)")
    }

    @Test("every wrong value a golden pins is still wrong", arguments: KnownGoldenDefects().entries)
    func knownDefectPersists(entry: KnownGoldenDefects.Entry) throws {
        let fixture = try #require(Self.fixtures.first { $0.fileName == entry.fileName })
        let isFixed = try entry.isFixed(try ParserGoldenCorpus().artifact(of: fixture))
        withKnownIssue("#\(entry.issue): \(entry.defect)") {
            #expect(isFixed)
        }
    }

    @Test("every language covers types, members and edge cases in at least three fixtures",
          arguments: AnalysisService.standardParsers.map(\.language))
    func languageIsCoveredInDepth(language: CodeArtifact.SourceLanguage) throws {
        let corpus = ParserGoldenCorpus()
        let fixtures = try Self.fixtures.filter { try corpus.artifact(of: $0).metadata.sourceLanguage == language }
        #expect(fixtures.count >= 3, "\(language.rawValue) has only \(fixtures.count) fixtures")
        let covered = fixtures.reduce(into: Set<ParserGoldenCorpus.Aspect>()) { $0.formUnion($1.covers) }
        #expect(covered == Set(ParserGoldenCorpus.Aspect.allCases), "\(language.rawValue) covers only \(covered)")
    }
}
