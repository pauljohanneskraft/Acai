import Foundation
import Testing
import AcaiCore
import AcaiLibrary

/// Holds every extension a registered parser claims to the golden of the grammar it belongs to.
@Suite("Grammar routes")
struct GrammarRouteTests {

    struct Route: Sendable, CustomStringConvertible {
        let parser: any CodeParser
        let fileExtension: String

        var description: String { ".\(fileExtension)" }
    }

    static let routes = AnalysisService.standardParsers.flatMap { parser in
        parser.fileExtensions.map { Route(parser: parser, fileExtension: $0) }
    }

    /// Each fixture holds syntax that the other grammar its language could be routed to rejects or reads differently.
    static let pinnedFixtures: [String: [String]] = [
        "swift": ["Edges.swift"],
        "kt": ["edges.kt"], "kts": ["release.kts"],
        "java": ["Edges.java"],
        "ts": ["edges.ts"], "mts": ["edges.ts"], "cts": ["edges.ts"], "tsx": ["storefront.tsx"],
        "js": ["storefront.jsx"], "jsx": ["storefront.jsx"], "mjs": ["storefront.jsx"], "cjs": ["storefront.jsx"],
        "dart": ["types.dart"],
        "py": ["classes.py"],
        "c": ["edges.c"], "h": ["ledger.h", "codec.h", "canvas.h"],
        "cpp": ["edges.cpp"], "cc": ["edges.cpp"], "cxx": ["edges.cpp"], "c++": ["edges.cpp"],
        "hpp": ["edges.cpp"], "hh": ["edges.cpp"], "hxx": ["edges.cpp"], "h++": ["edges.cpp"],
        "ipp": ["edges.cpp"], "tpp": ["edges.cpp"]
    ]

    @Test("every claimed extension reproduces the golden of its grammar",
          .enabled(if: !ParserGoldenCorpus().isRecording), arguments: routes)
    func routeReachesPinnedGrammar(route: Route) throws {
        let corpus = ParserGoldenCorpus()
        let pinned = try #require(
            Self.pinnedFixtures[route.fileExtension], "no golden pins the grammar \(route) is parsed with"
        )
        for name in pinned {
            let fixture = try #require(ParserGoldenTests.fixtures.first { $0.fileName == name })
            let routedName = "\((name as NSString).deletingPathExtension).\(route.fileExtension)"
            let artifact = route.parser.parse(source: try corpus.source(of: fixture), fileName: routedName)
            let golden = try corpus.golden(of: fixture)
                .replacingOccurrences(of: "\"\(name)\"", with: "\"\(routedName)\"")
            #expect(try CodeArtifactSnapshot(artifact: artifact).json() == golden, "\(route) does not match \(name)")
        }
    }

    @Test("a header is parsed as the language its content is written in", arguments: [
        ("ledger.h", CodeArtifact.SourceLanguage.c), ("codec.h", .c), ("canvas.h", .cpp)
    ])
    func headerReportsItsLanguage(fileName: String, language: CodeArtifact.SourceLanguage) throws {
        let fixture = try #require(ParserGoldenTests.fixtures.first { $0.fileName == fileName })
        #expect(try ParserGoldenCorpus().artifact(of: fixture).metadata.sourceLanguage == language)
    }
}
