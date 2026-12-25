import Foundation
import Testing
import AcaiCore
@testable import AcaiQuality

@Suite("Quality: Rules file version")
struct QualityRulesVersionTests {

    private func decode(_ json: String) throws -> QualityRules {
        try JSONDecoder().decode(QualityRules.self, from: Data(json.utf8))
    }

    @Test func aFileWithoutTheKeyReadsAsVersionOne() throws {
        let rules = try decode("{}")
        #expect(rules.version == 1)
    }

    @Test func theCurrentVersionIsAccepted() throws {
        let rules = try decode(#"{"version": \#(QualityRules.currentVersion), "includeGenerated": true}"#)
        #expect(rules.version == QualityRules.currentVersion)
        #expect(rules.includeGenerated)
    }

    @Test func aNewerVersionIsRejectedNamingBothVersions() {
        let newer = QualityRules.currentVersion + 1
        let error = #expect(throws: UnsupportedRulesVersion.self) {
            try decode(#"{"version": \#(newer)}"#)
        }
        #expect(error?.found == newer)
        #expect(error?.supported == QualityRules.currentVersion)
        let message = error?.errorDescription ?? ""
        #expect(message.contains("\(newer)"))
        #expect(message.contains("\(QualityRules.currentVersion)"))
    }

    @Test func aNewerVersionIsRejectedBeforeTheRestOfTheFileIsRead() {
        // The unreadable `budgets` must not mask the version, which is the real reason this fails.
        #expect(throws: UnsupportedRulesVersion.self) {
            try decode(#"{"version": \#(QualityRules.currentVersion + 1), "budgets": 5}"#)
        }
    }

    @Test(arguments: [0, -1])
    func aVersionBelowOneIsRejected(version: Int) {
        let error = #expect(throws: UnsupportedRulesVersion.self) {
            try decode(#"{"version": \#(version)}"#)
        }
        #expect(error?.found == version)
        #expect(error?.errorDescription?.contains("not a valid version") == true)
    }

    @Test func aNewerVersionBesideAnUnknownSectionIsRejectedAsAVersionProblem() {
        #expect(throws: UnsupportedRulesVersion.self) {
            try decode(#"{"version": \#(QualityRules.currentVersion + 1), "futureSection": {}}"#)
        }
    }

    @Test func encodingWritesTheVersion() throws {
        let encoded = try JSONEncoder().encode(QualityRules())
        let fields = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        #expect(fields?["version"] as? Int == QualityRules.currentVersion)
    }

    @Test func encodingWritesTheCurrentVersionWhateverVersionWasHeld() throws {
        let encoded = try JSONEncoder().encode(QualityRules(version: QualityRules.currentVersion - 1))
        let fields = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        #expect(fields?["version"] as? Int == QualityRules.currentVersion)
    }

    @Test func encodingRoundTripsEverySection() throws {
        let rules = QualityRules(
            cycles: CycleRule(scope: .modules),
            budgets: MetricBudget.defaultSmellBudgets,
            includeGenerated: true)
        let encoded = try JSONEncoder().encode(rules)
        #expect(try JSONDecoder().decode(QualityRules.self, from: encoded) == rules)
    }

    @Test func theStarterDraftDeclaresTheCurrentVersion() {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift), types: [], relationships: [])
        let graph = GraphView(
            artifact: artifact, languageResolver: LanguageConfigurationResolver(single: .test))
        let yaml = StarterQualityRules(graph: graph, includeGenerated: false).yaml
        #expect(yaml.contains("version: \(QualityRules.currentVersion)"))
    }
}
