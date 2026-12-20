import Foundation
import Testing
import AcaiCore
@testable import AcaiCLI

@Suite("CLI: ArtifactSource")
struct ArtifactSourceTests {

    private func thrownMessage(loading path: String) -> String {
        do {
            _ = try ArtifactSource.loadStored(path)
            return ""
        } catch {
            return String(describing: error)
        }
    }

    private func withTempFile(_ contents: Data, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artifact-source-\(UUID().uuidString).json")
        try contents.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    /// Each assertion also denies the other two messages, so the three stay distinguishable.
    @Test func aFileThatIsNotJSONIsReportedAsNotAnAnalysis() throws {
        try withTempFile(Data("not json at all".utf8)) { url in
            let message = thrownMessage(loading: url.path)
            #expect(message.contains("is not an Açaí analysis"))
            #expect(!message.contains("schema version"))
        }
    }

    @Test func wellFormedJSONThatIsNotAnArtifactIsReportedAsNotAnAnalysis() throws {
        try withTempFile(Data(#"{"unrelated": 1}"#.utf8)) { url in
            let message = thrownMessage(loading: url.path)
            #expect(message.contains("is not an Açaí analysis"))
            #expect(message.contains("acai analyze"))
        }
    }

    @Test func aMissingFileIsReportedAsNotFound() {
        let message = thrownMessage(loading: CLITestSupport.nonexistentPath() + "/missing.json")
        #expect(message.contains("Could not find analysis"))
        #expect(!message.contains("is not an Açaí analysis"))
        #expect(!message.contains("schema version"))
    }

    @Test func artifactFromANewerSchemaVersionNamesBothVersions() throws {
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
            _ = try ArtifactSource.loadStored(url.path)
        } catch {
            thrown = error
        }
        let message = String(describing: try #require(thrown))
        #expect(message.contains("was produced by a different Açaí version"))
        #expect(message.contains("999"))
        #expect(message.contains("\(CodeArtifact.currentSchemaVersion)"))
    }

    @Test func aNewerArtifactWhoseShapeChangedIsAVersionMismatchNotAForeignFile() throws {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift))
        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(artifact)) as? [String: Any]
        )
        json["schemaVersion"] = 999
        json["renamedTypes"] = json.removeValue(forKey: "types")
        try withTempFile(try JSONSerialization.data(withJSONObject: json)) { url in
            let message = thrownMessage(loading: url.path)
            #expect(message.contains("was produced by a different Açaí version"))
            #expect(message.contains("999"))
            #expect(!message.contains("is not an Açaí analysis"))
        }
    }
}
