import Foundation
import Testing
import AcaiQuality

/// A rules file's keys are its whole interface, so one the schema doesn't name is an error rather
/// than a silently dropped rule — including `includeGeneratedTypes`, the key's earlier spelling.
@Suite("Quality: strict rules decoding")
struct StrictRulesDecodingTests {

    private func decode(_ json: String) throws -> QualityRules {
        try JSONDecoder().decode(QualityRules.self, from: Data(json.utf8))
    }

    private func decodeFailure(_ json: String) -> String? {
        do {
            _ = try decode(json)
            return nil
        } catch let error as DecodingError {
            guard case .dataCorrupted(let context) = error else { return nil }
            return context.debugDescription
        } catch {
            return nil
        }
    }

    @Test func everyDocumentedSectionStillDecodes() throws {
        let rules = try decode("""
        {"forbidden": [], "cycles": {"scope": "modules"}, "budgets": [], "contracts": [],
         "movements": [], "includeGenerated": true}
        """)
        #expect(rules.includeGenerated == true)
        #expect(rules.cycles != nil)
    }

    @Test func anUnrecognisedKeyIsRejectedByName() throws {
        let message = try #require(decodeFailure(#"{"budgts": []}"#))
        #expect(message.contains("'budgts'"))
        #expect(message.contains("budgets"))
    }

    @Test func theEarlierIncludeGeneratedTypesSpellingIsRejected() throws {
        let message = try #require(decodeFailure(#"{"includeGeneratedTypes": true}"#))
        #expect(message.contains("'includeGeneratedTypes'"))
        #expect(message.contains("includeGenerated"))
    }

    @Test func severalUnrecognisedKeysAreAllNamed() throws {
        let message = try #require(decodeFailure(#"{"zebra": 1, "alpha": 2}"#))
        #expect(message.contains("'alpha', 'zebra'"))
    }

    /// Guards the strict decoder itself: a property added without its key would otherwise be dropped
    /// on encode and then rejected on read.
    @Test func everyEncodedKeyIsOneTheDecoderAccepts() throws {
        let populated = QualityRules(
            forbidden: [DependencyRule(from: Selector(module: "A"), to: Selector(module: "B"))],
            cycles: CycleRule(scope: .modules),
            budgets: [MetricBudget(metric: .fanOut, max: 1)],
            layers: LayerRule(layers: [LayerRule.Layer(name: "A", selector: Selector(module: "A"))]),
            contracts: [StereotypeContract(into: Selector(module: "A"), only: Selector(module: "B"))],
            movements: [MetricMovement(metric: .fanOut)],
            includeGenerated: true)
        let encoded = try #require(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(populated)) as? [String: Any])

        #expect(encoded.keys.count == 7)
        #expect(throws: Never.self) {
            _ = try JSONDecoder().decode(QualityRules.self, from: try JSONEncoder().encode(populated))
        }
    }
}
