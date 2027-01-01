import Foundation
import Testing
@testable import AcaiCore

@Suite("Source Tree State")
struct SourceTreeStateTests {
    private struct FixtureParser: CodeParser {
        let language = CodeArtifact.SourceLanguage(rawValue: "fixture")
        let fileExtensions = ["fx"]
        let configuration = LanguageConfiguration(excludedDirectories: ["vendored"])

        func parse(source: String, fileName: String) -> CodeArtifact {
            CodeArtifact(metadata: .init(sourceLanguage: language))
        }
    }

    private struct Detector: BuildSystemDetector {
        let name = "Fixture"
        let sourceDirectory: URL

        func isPresent(at root: URL) -> Bool { true }

        func discoverSourceSpecs(
            at root: URL, requestedLanguages: [CodeArtifact.SourceLanguage]
        ) -> [SourceSpec] {
            [SourceSpec(language: .init(rawValue: "fixture"), sourceDirs: [sourceDirectory], root: root)]
        }
    }

    private func withProject(_ body: (_ project: URL, _ outside: URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SourceTreeStateTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // A prefix of the sibling's name, so comparing paths by plain prefix would mistake one for the other.
        let project = root.appendingPathComponent("project", isDirectory: true)
        let outside = root.appendingPathComponent("project-shared", isDirectory: true)
        for directory in [project.appendingPathComponent("Inner", isDirectory: true), outside] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try "a".write(to: directory.appendingPathComponent("A.fx"), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createDirectory(
            at: outside.appendingPathComponent("Empty"), withIntermediateDirectories: false)
        try body(project, outside)
    }

    private func readsOutside(_ project: URL, sourceDirectory: URL? = nil) -> Bool {
        let parsers = [FixtureParser()]
        let discovery = sourceDirectory.map {
            ProjectDiscovery(detectors: [Detector(sourceDirectory: $0)], fallback: FallbackDetector(parsers: parsers))
        }
        return AnalysisService(parsers: parsers, projectDiscovery: discovery)
            .sourceTreeState(of: project, allowedLanguages: []).readsOutsideDirectory
    }

    @Test(arguments: [
        ("Link", "../project-shared"), ("Link.fx", "../project-shared/A.fx"),
        (".gitignore", "../project-shared/A.fx"), ("Link", "../project-shared/Missing"),
        ("Link", "../project-shared/Empty")
    ])
    func aLinkOutOfTheDirectoryIsReadOutsideIt(name: String, destination: String) throws {
        try withProject { project, _ in
            try FileManager.default.createSymbolicLink(
                atPath: project.appendingPathComponent(name).path, withDestinationPath: destination)
            #expect(readsOutside(project))
        }
    }

    @Test(arguments: [
        ("Link", "Inner"), ("Link.fx", "Inner/A.fx"),
        ("vendored", "../project-shared"), (".hidden", "../project-shared/A.fx")
    ])
    func aLinkThatStaysInsideOrIsNeverReadIsNotOutside(name: String, destination: String) throws {
        try withProject { project, _ in
            #expect(!readsOutside(project))
            try FileManager.default.createSymbolicLink(
                atPath: project.appendingPathComponent(name).path, withDestinationPath: destination)
            #expect(!readsOutside(project))
        }
    }

    @Test func aSourceDirectoryBesideTheProjectIsOutside() throws {
        try withProject { project, outside in
            #expect(readsOutside(project, sourceDirectory: outside))
            #expect(!readsOutside(project, sourceDirectory: project.appendingPathComponent("Inner")))
        }
    }
}
