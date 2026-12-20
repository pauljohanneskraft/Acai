import Foundation
import AcaiCore
import AcaiLibrary

/// The feature matrix's on-disk corpus: one directory per canonical language feature, holding one
/// idiomatic snippet per language (or a `.waiver` saying why the language cannot express it) beside
/// the single hand-written `<feature>.expected.json` every language has to normalise to.
///
/// Read by `#filePath`, like `ParserGoldenCorpus` — the snippets are `excluded` in `Package.swift` so
/// SwiftPM leaves the `.swift`/`.c`/`.cpp` ones as parser input instead of compiling them into this
/// target.
///
/// A snippet's methods return a real value rather than void: "no result" is an *absent* return type in
/// Swift and Kotlin and an explicit `void`/`None` in Java, Dart, TypeScript, Python and C++, and that
/// difference is one the diagram faithfully shows, so the matrix keeps it out of the snippets instead
/// of normalising it away.
struct ContractFeatureCorpus {

    /// One language's place in the matrix: the file stem its snippets use, the extension it parses
    /// under, and the parser plus configuration the engine really uses for it.
    struct Language: Sendable, CustomStringConvertible {
        let stem: String
        let fileExtension: String
        let parser: any CodeParser
        let lineComment: String
        /// Another parser's extension the engine also routes this language's files through.
        let foreignRoutes: [Route]

        init(
            stem: String, fileExtension: String, parser: any CodeParser, lineComment: String = "//",
            foreignRoutes: [Route] = []
        ) {
            self.stem = stem
            self.fileExtension = fileExtension
            self.parser = parser
            self.lineComment = lineComment
            self.foreignRoutes = foreignRoutes
        }

        var description: String { stem }

        var routes: [Route] {
            parser.fileExtensions.map { Route(parser: parser, fileExtension: $0) } + foreignRoutes
        }

        var configuration: LanguageConfiguration {
            AnalysisService.standard.registry.configuration(for: parser.language) ?? parser.configuration
        }
    }

    struct Route: Sendable {
        let parser: any CodeParser
        let fileExtension: String
    }

    enum Failure: Error, CustomStringConvertible {
        case missingSnippet(feature: String, language: String, expectedPath: String, waiverPath: String)
        case emptyWaiver(feature: String, language: String, path: String)
        case missingExpectation(feature: String, path: String)
        case unknownFeatureReference(feature: String, language: String, path: String, reference: String)

        var description: String {
            switch self {
            case .missingSnippet(let feature, let language, let expectedPath, let waiverPath):
                return "'\(feature)' has no \(language) snippet. Add \(expectedPath), or — only if the "
                    + "language genuinely cannot express the feature — \(waiverPath) with a one-line reason."
            case .emptyWaiver(let feature, let language, let path):
                return "\(path) waives '\(feature)' for \(language) without a reason; state why the "
                    + "language cannot express the feature."
            case .missingExpectation(let feature, let path):
                return "'\(feature)' has no expected shape at \(path)."
            case .unknownFeatureReference(let feature, let language, let path, let reference):
                return "\(path) waives '\(feature)' for \(language) by pointing at '\(reference)', which is "
                    + "not a feature directory. Cite a feature that exists, or reword the text so it no longer reads "
                    + "as a citation."
            }
        }
    }

    let directory: URL

    init(testFile: StaticString = #filePath) {
        directory = URL(fileURLWithPath: "\(testFile)")
            .deletingLastPathComponent()
            .appendingPathComponent("Features")
    }

    /// Every language `AnalysisService.standard` parses. JavaScript is listed separately from
    /// TypeScript: it is a different parser with no type annotations, so it earns its own row (and its
    /// own waivers) rather than hiding behind TypeScript's.
    let languages: [Language] = [
        Language(stem: "swift", fileExtension: "swift", parser: SwiftCodeParser()),
        Language(stem: "kotlin", fileExtension: "kt", parser: KotlinCodeParser()),
        Language(stem: "java", fileExtension: "java", parser: JavaCodeParser()),
        Language(stem: "typescript", fileExtension: "ts", parser: JSCodeParser(isTypeScript: true)),
        Language(stem: "javascript", fileExtension: "js", parser: JSCodeParser(isTypeScript: false)),
        Language(stem: "dart", fileExtension: "dart", parser: DartCodeParser()),
        Language(stem: "python", fileExtension: "py", parser: PythonCodeParser(), lineComment: "#"),
        Language(stem: "c", fileExtension: "c", parser: CCodeParser()),
        Language(
            stem: "cpp", fileExtension: "cpp", parser: CppCodeParser(),
            foreignRoutes: [Route(parser: CCodeParser(), fileExtension: "h")])
    ]

    /// Derived from the directory listing, so adding a feature folder is all it takes to hold every
    /// language to it.
    var features: [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return contents
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .sorted()
    }

    func snippetURL(feature: String, language: Language) -> URL {
        directory
            .appendingPathComponent(feature)
            .appendingPathComponent("\(language.stem).\(language.fileExtension)")
    }

    func waiverURL(feature: String, language: Language) -> URL {
        directory.appendingPathComponent(feature).appendingPathComponent("\(language.stem).waiver")
    }

    func expectationURL(feature: String) -> URL {
        directory.appendingPathComponent("\(feature).expected.json")
    }

    /// The reason this language is excused from the feature, or `nil` when it must provide a snippet.
    func waiver(feature: String, language: Language) throws -> String? {
        let url = waiverURL(feature: feature, language: language)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let reason = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            throw Failure.emptyWaiver(feature: feature, language: language.stem, path: relativePath(of: url))
        }
        return reason
    }

    func snippet(feature: String, language: Language) throws -> (source: String, fileName: String) {
        let url = snippetURL(feature: feature, language: language)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw Failure.missingSnippet(
                feature: feature, language: language.stem,
                expectedPath: relativePath(of: url),
                waiverPath: relativePath(of: waiverURL(feature: feature, language: language)))
        }
        return (try String(contentsOf: url, encoding: .utf8), url.lastPathComponent)
    }

    func expectation(feature: String) throws -> ContractExpectation {
        let url = expectationURL(feature: feature)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw Failure.missingExpectation(feature: feature, path: relativePath(of: url))
        }
        return try JSONDecoder().decode(ContractExpectation.self, from: Data(contentsOf: url))
    }

    /// A backticked kebab-case token, or whatever follows "covered by", reads as a feature citation.
    func citedFeatures(in waiver: String) -> Set<String> {
        let backticked = waiver.components(separatedBy: "`")
            .enumerated()
            .filter { !$0.offset.isMultiple(of: 2) }
            .map(\.element)
        let coveredBy = waiver.components(separatedBy: "covered by ")
            .dropFirst()
            .compactMap { $0.split(whereSeparator: \.isWhitespace).first }
            .map { String($0.trimmingCharacters(in: CharacterSet(charactersIn: "`.,;:"))) }
        return Set((backticked + coveredBy).filter { token in
            token.contains("-") && token.allSatisfy { character in
                character == "-" || character.isNumber || (character.isLetter && character.isLowercase)
            }
        })
    }

    /// The shape `language` produces for `feature`, through the same parse → enrich path the engine
    /// runs, then the normaliser.
    func shape(feature: String, language: Language) throws -> ContractShape {
        let enriched = try artifact(feature: feature, language: language)
        return ContractNormalizer(configuration: language.configuration).shape(of: enriched)
    }

    func artifact(feature: String, language: Language) throws -> CodeArtifact {
        let snippet = try self.snippet(feature: feature, language: language)
        return artifact(source: snippet.source, fileName: snippet.fileName, language: language)
    }

    func artifact(source: String, fileName: String, language: Language) -> CodeArtifact {
        artifact(source: source, fileName: fileName, language: language, parser: language.parser)
    }

    func artifact(source: String, fileName: String, language: Language, parser: any CodeParser) -> CodeArtifact {
        parser
            .parse(source: source, fileName: fileName)
            .enriched(configuration: language.configuration)
    }

    func contractSnippet(feature: String, language: Language) throws -> ContractSnippet {
        let snippet = try snippet(feature: feature, language: language)
        return ContractSnippet(
            feature: feature, language: language, source: snippet.source, fileName: snippet.fileName,
            parser: language.parser)
    }

    private func relativePath(of url: URL) -> String {
        let components = url.pathComponents
        guard let root = components.lastIndex(of: "Tests") else { return url.path }
        return components[root...].joined(separator: "/")
    }
}
