import Foundation
import Testing
import AcaiLibrary
@testable import AcaiCLI

/// Every rules file this repository ships, documents or generates has to decode strictly.
@Suite("Rules file examples", .timeLimit(.minutes(2)))
struct RulesFileExamplesTests {

    private let topLevelKeys = [
        "version", "forbidden", "cycles", "budgets", "layers", "contracts", "movements", "includeGenerated"
    ]

    private var repositoryRoot: URL {
        URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// A leading top-level key is what tells a rules example from the workflow YAML beside it.
    private func rulesExamples(in markdown: String) -> [String] {
        var examples: [String] = []
        var block: [Substring]?
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("```yaml") {
                block = []
            } else if line.hasPrefix("```"), let collected = block {
                let text = collected.joined(separator: "\n")
                if topLevelKeys.contains(where: { text.hasPrefix("\($0):") }) {
                    examples.append(text)
                }
                block = nil
            } else {
                block?.append(line)
            }
        }
        return examples
    }

    private var documentedExamples: [(page: String, yaml: String)] {
        ["Sources/AcaiCLI/AcaiCLI.docc/AcaiCLI.md", "Sources/AcaiMCP/AcaiMCP.docc/AcaiMCP.md"]
            .flatMap { page -> [(String, String)] in
                let markdown = (try? String(
                    contentsOf: repositoryRoot.appending(path: page), encoding: .utf8)) ?? ""
                return rulesExamples(in: markdown).map { (page, $0) }
            }
    }

    @Test("Every rules example in the DocC pages decodes")
    func documentedExamplesDecode() throws {
        let examples = documentedExamples
        // Guards the sweep: a selector that matched nothing would pass it vacuously.
        #expect(examples.count >= 4)
        for (page, yaml) in examples {
            #expect(throws: Never.self, Comment(rawValue: "\(page):\n\(yaml)")) {
                _ = try QualityRules.load(yaml: yaml)
            }
        }
    }

    @Test("Every rules file checked into the repository decodes")
    func checkedInRulesFilesDecode() throws {
        for path in ["quality.yml", "App/AcaiUITests/Fixtures/seeded/quality.yml"] {
            let yaml = try String(contentsOf: repositoryRoot.appending(path: path), encoding: .utf8)
            #expect(throws: Never.self, Comment(rawValue: path)) {
                _ = try QualityRules.load(yaml: yaml)
            }
        }
    }

    @Test("What `acai rules` generates decodes")
    func starterRulesDecode() async throws {
        try await CLITestSupport.withTempDirectory { dir in
            try CLITestSupport.writeSampleSwiftSource(in: dir)
            let artifact = try await AnalysisService.standard.analyzeProject(at: dir, allowedLanguages: [])
            let graph = GraphView(artifact: artifact, languageResolver: artifact.standardLanguageResolver)
            for includeGenerated in [false, true] {
                let yaml = StarterQualityRules(graph: graph, includeGenerated: includeGenerated).yaml

                let rules = try QualityRules.load(yaml: yaml)
                #expect(rules.ruleCount > 0)
                #expect(rules.includeGenerated == includeGenerated)
            }
        }
    }
}
