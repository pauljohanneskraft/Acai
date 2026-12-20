import Foundation
import Testing
import AcaiCore
import AcaiLibrary

/// Checks each artifact against its own source, so a wrong value a golden pinned is still caught.
@Suite("Artifacts agree with their source", .timeLimit(.minutes(1)))
struct SourceFidelityTests {

    struct DeclaredAllowance: Sendable, CustomStringConvertible {
        let language: CodeArtifact.SourceLanguage
        let index: Int
        let reason: String

        var description: String { "\(language.rawValue): \(reason)" }
    }

    static let corpus = SourceFidelityCorpus()
    static let subjects = corpus.subjects
    static let differences = SourceFidelityDifferences()
    static let declaredAllowances = differences.byLanguage
        .sorted { $0.key.rawValue < $1.key.rawValue }
        .flatMap { language, difference in
            difference.allowances.indices.map {
                DeclaredAllowance(language: language, index: $0, reason: difference.allowances[$0].reason)
            }
        }

    @Test("every fixture and snippet is checked")
    func corpusCoversBothSets() {
        #expect(Self.corpus.goldenSubjects.count >= 17, "the golden fixtures are not being found")
        #expect(Self.corpus.contractSubjects.count >= 200, "the contract snippets are not being found")
        #expect(
            Set(Self.subjects.map(\.parser.language)).count == AnalysisService.standardParsers.count,
            "a registered language contributes no subject"
        )
    }

    @Test("a parsed artifact agrees with its source", arguments: subjects)
    func agreesWithSource(subject: SourceFidelityCorpus.Subject) throws {
        let violations = try self.violations(of: subject)
        let known = KnownParserIssues().entries(for: subject)
        let uncovered = violations.filter { violation in !known.contains { $0.matches(violation) } }
        #expect(uncovered.isEmpty, report(uncovered, of: subject))

        for entry in known {
            withKnownIssue(Comment(rawValue: entry.issue)) {
                let covered = violations.filter(entry.matches)
                #expect(covered.isEmpty, report(covered, of: subject))
            }
        }
    }

    @Test("every known issue names a subject in the corpus")
    func knownIssuesNameSubjects() {
        let labels = Set(Self.subjects.map(\.label))
        for entry in KnownParserIssues().entries {
            #expect(labels.contains(entry.subject), "no subject '\(entry.subject)' for: \(entry.issue)")
        }
    }

    @Test("every declared language difference excuses a violation", arguments: declaredAllowances)
    func allowanceIsLoadBearing(allowance: DeclaredAllowance) throws {
        let difference = Self.differences.difference(for: allowance.language)
        var excused = 0
        for subject in Self.subjects {
            let artifact = try Self.corpus.artifact(of: subject)
            guard artifact.metadata.sourceLanguage == allowance.language else { continue }
            let text = SourceText(try Self.corpus.source(of: subject))
            let with = SourceFidelityCheck(text: text, artifact: artifact, difference: difference).violations
            let without = SourceFidelityCheck(
                text: text, artifact: artifact, difference: difference.removing(at: allowance.index)
            ).violations
            excused += without.filter { !with.contains($0) }.count
        }
        #expect(excused > 0, "nothing in the corpus needs this declared difference: \(allowance)")
    }

    @Test("checking the whole corpus stays inside its budget")
    func staysInsideItsBudget() throws {
        let subjects = Self.subjects
        let elapsed = try ContinuousClock().measure {
            for subject in subjects {
                _ = try violations(of: subject)
            }
        }
        #expect(
            elapsed < .seconds(10),
            "checking \(subjects.count) subjects took \(elapsed), over this suite's 10-second budget"
        )
    }

    private func violations(of subject: SourceFidelityCorpus.Subject) throws -> [FidelityViolation] {
        let artifact = try Self.corpus.artifact(of: subject)
        return SourceFidelityCheck(
            text: SourceText(try Self.corpus.source(of: subject)),
            artifact: artifact,
            difference: Self.differences.difference(for: artifact.metadata.sourceLanguage)
        ).violations
    }

    private func report(_ violations: [FidelityViolation], of subject: SourceFidelityCorpus.Subject) -> Comment {
        Comment(rawValue: ([subject.label] + violations.map(\.description)).joined(separator: "\n"))
    }
}
