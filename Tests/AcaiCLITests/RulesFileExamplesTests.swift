import Foundation
import Testing
import AcaiLibrary
@testable import AcaiCLI

/// The strict decoder makes an unrecognised key an error, so every rules file this repository ships
/// or documents has to decode under it: the DocC examples, the checked-in `quality.yml` files, and
/// whatever `acai rules` writes for a project to start from.
@Suite("Rules file examples", .timeLimit(.minutes(2)))
struct RulesFileExamplesTests {

    private let topLevelKeys = [
        "forbidden", "cycles", "budgets", "layers", "contracts", "movements", "includeGenerated"
    ]

    private var repositoryRoot: URL {
        URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// A rules example always opens on a top-level key, which is what tells it apart from the
    /// workflow YAML on the same pages.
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
            let yaml = StarterQualityRules(graph: graph).yaml

            let rules = try QualityRules.load(yaml: yaml)
            #expect(rules.ruleCount > 0)
        }
    }
}
