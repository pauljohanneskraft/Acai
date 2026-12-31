import Foundation
import Testing
import AcaiCore

// Acceptance test for issue #69: a consumer can add a brand-new language entirely from the outside
// — its own `SourceLanguage` value, parser, `LanguageConfiguration`, and `BuildSystemDetector` — and
// the agnostic engine honours all of it. Nothing in AcaiCore (or any other agnostic target) is
// touched: everything below is declared here, in the "external" test module.

extension CodeArtifact.SourceLanguage {
    /// An entirely new language, defined outside the package — impossible with a closed enum.
    fileprivate static let fake = CodeArtifact.SourceLanguage(rawValue: "fake")
}

private struct FakeLangParser: CodeParser {
    var language: CodeArtifact.SourceLanguage { .fake }
    var fileExtensions: [String] { ["fk"] }

    var configuration: LanguageConfiguration {
        LanguageConfiguration(
            primitiveTypeNames: ["FakeInt", "FakeString"],
            collectionTypeNames: ["FakeList"],
            annotationStereotypes: ["fakeentity": "entity"],
            generatedCodeFilter: GeneratedCodeFilter(
                displayName: "Fake Generated Types",
                explanation: "Hides .gen.fk files and $$-prefixed types.",
                fileSuffixes: [".gen.fk"],
                typeNamePatterns: [NamePattern(prefix: "$$")]
            ),
            excludedDirectories: ["fake_modules"]
        )
    }

    func parse(source: String, fileName: String) -> CodeArtifact {
        CodeArtifact(metadata: .init(sourceLanguage: .fake, filePaths: [fileName]))
    }
}

private func ref(_ name: String) -> TypeReference { TypeReference(name: name) }

@Suite("External language plugin")
struct ExternalLanguagePluginTests {

    private func widget(properties: [Member]) -> TypeDeclaration {
        TypeDeclaration(
            id: "Widget", name: "Widget", qualifiedName: "Widget", kind: .class,
            accessLevel: .public, members: properties)
    }

    private func property(_ name: String, type: String) -> Member {
        Member(name: name, kind: .property, accessLevel: .public, type: ref(type))
    }

    @Test("enrichment classifies type names using the external language's configuration")
    func enrichmentHonoursExternalClassification() {
        let parser = FakeLangParser()
        let widget = widget(properties: [
            property("count", type: "FakeInt"),       // external primitive — no edge
            property("items", type: "FakeList"),      // external collection — no edge
            property("engine", type: "Engine")        // real type — composition edge
        ])
        let engine = TypeDeclaration(
            id: "Engine", name: "Engine", qualifiedName: "Engine", kind: .class, accessLevel: .public)
        let artifact = CodeArtifact(
            metadata: .init(sourceLanguage: .fake), types: [widget, engine]
        )

        let enriched = artifact.enriched(configuration: parser.configuration)

        let targets = Set(enriched.relationships.map(\.target))
        #expect(targets.contains("Engine"))
        #expect(!targets.contains("FakeInt"))
        #expect(!targets.contains("FakeList"))
    }

    @Test("generated-code filtering uses the external language's filter")
    func generatedFilteringHonoursExternalFilter() throws {
        let parser = FakeLangParser()
        let real = TypeDeclaration(
            id: "Real", name: "Real", qualifiedName: "Real", kind: .class, accessLevel: .public)
        let byName = TypeDeclaration(
            id: "$$Gen", name: "$$Gen", qualifiedName: "$$Gen", kind: .class, accessLevel: .public)
        let byFile = TypeDeclaration(
            id: "Model", name: "Model", qualifiedName: "Model", kind: .class, accessLevel: .public,
            location: SourceLocation(filePath: "lib/model.gen.fk", line: 1, column: 1)
        )
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .fake), types: [real, byName, byFile])

        _ = try #require(parser.configuration.generatedCodeFilter)
        let filtered = artifact.filteringGeneratedTypes(
            using: LanguageConfigurationResolver(single: parser.configuration))

        let names = Set(filtered.types.map(\.name))
        #expect(names == ["Real"])
    }

    @Test("a registry built from external parsers resolves them, and returns nil for unknown")
    func registryResolvesExternalLanguage() {
        let registry = LanguageRegistry(parsers: [FakeLangParser()])
        #expect(registry.configuration(for: .fake)?.primitiveTypeNames.contains("FakeInt") == true)
        #expect(registry.configuration(for: CodeArtifact.SourceLanguage(rawValue: "unknown")) == nil)
        #expect(registry.excludedDirectories.contains("fake_modules"))
    }

    @Test("AnalysisService composes purely from the external parser")
    func analysisServiceComposesExternalParser() {
        let service = AnalysisService(parsers: [FakeLangParser()])
        #expect(service.parser(for: .fake) != nil)
        #expect(service.registry.configuration(for: .fake) != nil)
    }

    @Test("the source tree fingerprint leaves out the external language's excluded directories")
    func fingerprintHonoursExternalExclusions() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-external-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["src", "fake_modules"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let service = AnalysisService(parsers: [FakeLangParser()])
        let before = service.sourceTreeFingerprint(of: root, allowedLanguages: [])

        try "x".write(to: root.appendingPathComponent("fake_modules/a.fk"), atomically: true, encoding: .utf8)
        #expect(service.sourceTreeFingerprint(of: root, allowedLanguages: []) == before)

        try "x".write(to: root.appendingPathComponent("src/a.fk"), atomically: true, encoding: .utf8)
        #expect(service.sourceTreeFingerprint(of: root, allowedLanguages: []) != before)
    }

    @Test("an artifact with an unregistered language is refused by name, at any level")
    func unregisteredLanguagesAreRefused() throws {
        let registry = LanguageRegistry(parsers: [FakeLangParser()])
        let known = TypeDeclaration(
            id: "Outer", name: "Outer", qualifiedName: "Outer", kind: .class, accessLevel: .public)
        var outer = known
        outer.nestedTypes = [known.stampingSourceLanguage(.init(rawValue: "nested"))]

        try registry.validateLanguages(of: CodeArtifact(metadata: .init(sourceLanguage: .fake), types: [known]))
        #expect(throws: UnregisteredLanguageError(languages: [.init(rawValue: "nested")])) {
            try registry.validateLanguages(of: CodeArtifact(metadata: .init(sourceLanguage: .fake), types: [outer]))
        }
        #expect(throws: UnregisteredLanguageError(languages: [.init(rawValue: "unknown")])) {
            try registry.validateLanguages(
                of: CodeArtifact(metadata: .init(sourceLanguage: .init(rawValue: "unknown"))))
        }
    }

    @Test("finding no sources names no surface's option", arguments: [[], [CodeArtifact.SourceLanguage.fake]])
    func noSourcesErrorIsSurfaceNeutral(languages: [CodeArtifact.SourceLanguage]) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let error = await #expect(throws: NoSourceFilesError.self) {
            _ = try await AnalysisService(parsers: [FakeLangParser()])
                .analyzeProject(at: root, allowedLanguages: languages)
        }
        #expect(error?.requestedLanguages == languages)
        #expect(error?.localizedDescription.contains("--") == false)
    }
}
