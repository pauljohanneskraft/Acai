import Foundation
import Testing
import AcaiCore
import AcaiLibrary

/// Join partners are chosen here so the corpus is parsed once, not once per case.
struct ContractEquivalencePlan {
    struct Case: Sendable, CustomStringConvertible {
        let feature: String
        let language: ContractFeatureCorpus.Language
        let variation: any ContractSourceVariation

        var description: String { "\(feature)/\(language.stem): \(variation.name)" }
    }

    let cases: [Case]
    let unjoinable: [String]

    init(corpus: ContractFeatureCorpus) {
        var cases: [Case] = []
        var unjoinable: [String] = []
        for feature in corpus.features {
            for language in corpus.languages {
                guard (try? corpus.waiver(feature: feature, language: language)) == nil,
                      (try? corpus.snippet(feature: feature, language: language)) != nil else { continue }
                var variations: [any ContractSourceVariation] =
                    language.routes.map { ContractUppercaseExtension(route: $0) }
                variations += [
                    ContractCarriageReturnLineEndings(),
                    ContractLeadingComment(),
                    ContractBlankLinesAndTrailingWhitespace()
                ]
                do {
                    let partner = try ContractDisjointPartner(feature: feature, language: language, corpus: corpus)
                        .resolved()
                    variations += [
                        ContractJoinedSnippet(partner: partner, partnerComesFirst: false),
                        ContractJoinedSnippet(partner: partner, partnerComesFirst: true)
                    ]
                } catch {
                    unjoinable.append("\(feature)/\(language.stem): \(error)")
                }
                cases += variations.map { Case(feature: feature, language: language, variation: $0) }
            }
        }
        self.cases = cases
        self.unjoinable = unjoinable
    }
}

@Suite("Equivalent source, equivalent model")
struct ContractEquivalenceTests {

    static let corpus = ContractFeatureCorpus()
    static let plan = ContractEquivalencePlan(corpus: corpus)

    /// Case description → issue; an entry whose case passes again fails the suite.
    static let knownIssues: [String: String] = {
        let misreadClass = "Unfiled: tree-sitter-kotlin reads a class with two annotations as an expression when "
            + "another class follows, so its declaration is lost without a parse error"
        return [
            "annotation/kotlin: joined before abstract-type": misreadClass,
            "abstract-type/kotlin: joined after annotation": misreadClass
        ]
    }()

    @Test("a rewrite that cannot change what a snippet declares does not change its model",
          arguments: plan.cases)
    func variationPreservesTheArtifact(testCase: ContractEquivalencePlan.Case) throws {
        guard let issue = Self.knownIssues[testCase.description] else {
            return try expectEquivalence(testCase)
        }
        try withKnownIssue(Comment(rawValue: issue)) { try expectEquivalence(testCase) }
    }

    private func expectEquivalence(_ testCase: ContractEquivalencePlan.Case) throws {
        let corpus = Self.corpus
        let language = testCase.language
        let original = testCase.variation.original(
            of: try corpus.contractSnippet(feature: testCase.feature, language: language))
        let varied = testCase.variation.varied(original)
        let tolerance = testCase.variation.tolerance
        let actual = try ContractArtifactProjection(
            artifact: corpus.artifact(
                source: varied.source, fileName: varied.fileName, language: language, parser: original.parser),
            tolerance: tolerance.variedSide)
        let expected = try ContractArtifactProjection(
            union: [
                corpus.artifact(
                    source: original.source, fileName: original.fileName, language: language,
                    parser: original.parser)
            ] + varied.appended,
            tolerance: tolerance)
        #expect(
            actual == expected,
            """
            \(testCase) does not yield the original's artifact.

            expected:
            \(expected)

            actual:
            \(actual)
            """
        )
    }

    /// A variation that reached no snippet at all would pass by doing nothing.
    @Test("every variation reaches every language that provides a snippet")
    func everyVariationReachesEveryLanguage() throws {
        let corpus = Self.corpus
        let covered = try corpus.languages.filter { language in
            try corpus.features.contains { feature in
                try corpus.waiver(feature: feature, language: language) == nil
            }
        }
        #expect(!covered.isEmpty, "no language provides a snippet")
        for language in covered {
            let names = Set(
                Self.plan.cases
                    .filter { $0.language.stem == language.stem }
                    .map { $0.variation.name })
            #expect(
                names.contains("CRLF line endings"), "\(language.stem) is never checked under CRLF")
            #expect(
                names.contains(where: { $0.hasPrefix("uppercase .") }),
                "\(language.stem) is never checked under an uppercase extension")
            #expect(
                names.contains(where: { $0.hasPrefix("joined ") }),
                """
                no \(language.stem) snippet has a neighbour whose names are disjoint from its own, so \
                the join variation never runs for it
                """)
            for route in language.routes {
                #expect(
                    names.contains(ContractUppercaseExtension(route: route).name),
                    "\(language.stem) never parses a snippet as .\(route.fileExtension.uppercased())")
            }
        }
    }

    @Test("every snippet has a neighbour the join variation can append")
    func everySnippetIsJoinable() {
        #expect(
            Self.plan.unjoinable.isEmpty,
            """
            the join variation never runs for these snippets; rename a declaration in one of them, or \
            give the language another feature to pair with:
            \(Self.plan.unjoinable.sorted().joined(separator: "\n"))
            """)
    }
}
