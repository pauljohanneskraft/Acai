import Foundation
import Testing
import AcaiTestSupport

/// A journey costs its own launch on three platforms, and every shard's wall clock is dominated by
/// that rather than by the behaviour under test — so the suite's size is budgeted rather than left to
/// grow one reasonable-looking addition at a time.
///
/// Reaching this budget is not a reason to raise it. Prove the behaviour in a unit test and delete
/// the journey, or fold the new one into a journey that already reaches the same screen. Lowering the
/// number as journeys go is the point; raising it needs a reason in the commit that does it.
@Suite("Journey budget")
struct JourneyBudgetTests {
    private static let budget = 36

    private let journeysDirectory = RepositoryPaths().root.appendingPathComponent("App/AcaiUITests/Journeys")

    @Test func theSuiteStaysWithinItsJourneyBudget() throws {
        let files = try FileManager.default.contentsOfDirectory(at: journeysDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let counts = try files.map {
            let source = try String(contentsOf: $0, encoding: .utf8)
            return (name: $0.lastPathComponent, tests: JourneyDeclarations(source: source).names.count)
        }
        let total = counts.reduce(0) { $0 + $1.tests }
        let breakdown = counts
            .sorted { ($1.tests, $0.name) < ($0.tests, $1.name) }
            .map { "\($0.tests)  \($0.name)" }
            .joined(separator: "\n")

        #expect(total > 0, "found no journeys under \(journeysDirectory.path)")
        #expect(
            total <= Self.budget,
            """
            \(total) journeys against a budget of \(Self.budget). Prove the new behaviour in a unit \
            test, or fold it into a journey that already opens the same screen — see this suite's \
            documentation before changing the budget.
            \(breakdown)
            """
        )
        #expect(
            !counts.contains { $0.tests == 0 },
            "a journey file with no test method is dead weight\n\(breakdown)"
        )
    }

    @Test func everyFormOfTestDeclarationCountsOnce() {
        let source = """
            final class SampleJourneyTests: UIJourneyTestCase {
                func testPlain() {}
                @MainActor func testAttributed() async throws {}
                override
                    func testSplitOverLines()
                    async throws {
                    func testNested() {}
                }
                @Test func swiftTesting() {}
                @Test("Named", arguments: [1, 2])
                func swiftTestingWithArguments(_ value: Int) {}
                @Testing.Test func qualifiedSwiftTesting() {}
                @Test func testBothWays() {}
                #if os(iOS)
                func testOnlyOnPhones() {}
                #endif

                @MainActor func helper() {}
                func testing(_ name: String) {}
                private func testPrivately() {}
                fileprivate func testFilePrivately() {}
                static func testStatically() {}
                class func testOnTheClass() {}
                // func testCommentedOut() {}
                let text = "func testInAString() {}"
            }
            """

        #expect(JourneyDeclarations(source: source).names == [
            "testPlain", "testAttributed", "testSplitOverLines", "swiftTesting", "swiftTestingWithArguments",
            "qualifiedSwiftTesting", "testBothWays", "testOnlyOnPhones"
        ])
    }

    /// XCTest's own waits sleep a second before their first look.
    @Test func everyWaitLooksBeforeItSleeps() throws {
        let suite = journeysDirectory.deletingLastPathComponent()
        let sources = try #require(FileManager.default.enumerator(at: suite, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        let callers = try sources.filter {
            let source = try String(contentsOf: $0, encoding: .utf8)
            return source.contains("waitForExistence(timeout:") || source.contains("waitForNonExistence(timeout:")
        }

        #expect(
            callers.map(\.lastPathComponent) == ["Interaction.swift"],
            "wait through `appears(within:)`/`disappears(within:)` or the helpers built on them"
        )
    }
}
