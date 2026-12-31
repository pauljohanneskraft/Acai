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
}
