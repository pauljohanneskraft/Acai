import ArgumentParser
import Foundation
import Testing
import AcaiCore
@testable import AcaiCLI

@Suite("CLI: ArtifactSource")
struct ArtifactSourceTests {

    private func thrownMessage(loading path: String) async -> String {
        do {
            _ = try await StoredArtifactReference(value: path).load()
            return ""
        } catch {
            return String(describing: error)
        }
    }

    private func withTempFile(_ contents: Data, _ body: (URL) async throws -> Void) async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artifact-source-\(UUID().uuidString).json")
        try contents.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try await body(url)
    }

    /// Each assertion also denies the other two messages, so the three stay distinguishable.
    @Test func aFileThatIsNotJSONIsReportedAsNotAnAnalysis() async throws {
        try await withTempFile(Data("not json at all".utf8)) { url in
            let message = await thrownMessage(loading: url.path)
            #expect(message.contains("is not an Açaí analysis"))
            #expect(!message.contains("schema version"))
        }
    }

    @Test func wellFormedJSONThatIsNotAnArtifactIsReportedAsNotAnAnalysis() async throws {
        try await withTempFile(Data(#"{"unrelated": 1}"#.utf8)) { url in
            let message = await thrownMessage(loading: url.path)
            #expect(message.contains("is not an Açaí analysis"))
            #expect(message.contains("acai analyze"))
        }
    }

    @Test func aMissingFileIsReportedAsNotFound() async {
        let message = await thrownMessage(loading: CLITestSupport.nonexistentPath() + "/missing.json")
        #expect(message.contains("Could not find analysis"))
        #expect(!message.contains("is not an Açaí analysis"))
        #expect(!message.contains("schema version"))
    }

    @Test func artifactFromANewerSchemaVersionNamesBothVersions() async throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(artifact)) as? [String: Any]
        )
        json["schemaVersion"] = 999
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("future-schema-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        var thrown: Error?
        do {
            _ = try await StoredArtifactReference(value: url.path).load()
        } catch {
            thrown = error
        }
        let message = String(describing: try #require(thrown))
        #expect(message.contains("was produced by a different Açaí version"))
        #expect(message.contains("999"))
        #expect(message.contains("\(CodeArtifact.currentSchemaVersion)"))
    }

    @Test func aNewerArtifactWhoseShapeChangedIsAVersionMismatchNotAForeignFile() async throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(artifact)) as? [String: Any]
        )
        json["schemaVersion"] = 999
        json["renamedTypes"] = json.removeValue(forKey: "types")
        try await withTempFile(JSONSerialization.data(withJSONObject: json)) { url in
            let message = await thrownMessage(loading: url.path)
            #expect(message.contains("was produced by a different Açaí version"))
            #expect(message.contains("999"))
            #expect(!message.contains("is not an Açaí analysis"))
        }
    }

    @Test func anArtifactOfAnEarlierSchemaIsAVersionMismatch() async throws {
        try await withTempFile(Data(#"{"schemaVersion":5,"metadata":{"sourceLanguage":"swift"}}"#.utf8)) { url in
            let message = await thrownMessage(loading: url.path)
            #expect(message.contains(
                "has schema version 5 and this build reads \(CodeArtifact.currentSchemaVersion)"))
        }
    }

    @Test func artifactInAnUnknownLanguageIsRefusedByName() async throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .init(rawValue: "cobol")))
        try await withTempFile(JSONEncoder().encode(artifact)) { url in
            let message = await thrownMessage(loading: url.path)
            #expect(message.contains("can't be used"))
            #expect(message.contains("cobol"))
        }
    }

    @Test(arguments: [([String](), "supported language: swift"), (["kotlin"], "Change --language")])
    func aDirectoryWithoutSourcesIsExplainedInCommandLineTerms(languages: [String], hint: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("artifact-source-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for command in [["analyze", "--source", directory.path], ["store", "empty", directory.path]] {
            var parsed = try AcaiCommand.parseAsRoot(command + languages.flatMap { ["--language", $0] })
            var message = ""
            do {
                if var asynchronous = parsed as? AsyncParsableCommand {
                    try await asynchronous.run()
                } else {
                    try parsed.run()
                }
            } catch {
                message = String(describing: error)
            }
            #expect(message.contains(hint), "\(command[0]): \(message)")
        }
    }
}
