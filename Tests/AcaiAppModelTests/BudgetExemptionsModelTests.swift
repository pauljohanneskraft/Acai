import Testing
import Yams
import AcaiCore
import AcaiQuality
import AcaiAppModel

@Suite("Budget Exemptions Model")
struct BudgetExemptionsModelTests {

    /// Foundation's `ObjectiveC.Selector` makes the bare name ambiguous on Apple platforms.
    private typealias Selector = AcaiQuality.Selector

    private func budget(exclude: [Selector]? = nil) -> MetricBudget {
        MetricBudget(target: Selector(module: "App", exclude: exclude), metric: .weightedMethods, max: 40)
    }

    // MARK: - Add, edit, delete

    @Test func itStartsEmptyWhenTheBudgetHasNoCarveOuts() {
        let exemptions = BudgetExemptions(of: budget())
        #expect(exemptions.selectors.isEmpty)
        #expect(exemptions.stored == nil)
        #expect(exemptions.isValid)
    }

    @Test func itReadsTheBudgetsExistingCarveOuts() {
        let exemptions = BudgetExemptions(of: budget(exclude: [Selector(typeGlob: "*Visitor")]))
        #expect(exemptions.selectors.count == 1)
        #expect(exemptions.selectors.first?.typeGlob == "*Visitor")
    }

    @Test func itAddsAnEntryThatCannotBeSavedUntilItIsFilledIn() {
        var exemptions = BudgetExemptions(of: budget())
        exemptions.add()
        #expect(exemptions.selectors.count == 1)
        #expect(exemptions.problem(at: 0) == .exemptsEverything)
        #expect(!exemptions.isValid)
    }

    @Test func itEditsAnEntryInPlace() {
        var exemptions = BudgetExemptions(of: budget())
        exemptions.add()
        exemptions.update(Selector(typeGlob: "*Visitor"), at: 0)
        #expect(exemptions.selectors.first?.typeGlob == "*Visitor")
        #expect(exemptions.problem(at: 0) == nil)
        #expect(exemptions.isValid)
    }

    @Test func itDeletesAnEntry() {
        var exemptions = BudgetExemptions(
            of: budget(exclude: [Selector(typeGlob: "*Visitor"), Selector(module: "Generated")]))
        exemptions.remove(at: 0)
        #expect(exemptions.selectors.count == 1)
        #expect(exemptions.selectors.first?.module == "Generated")
    }

    @Test func itIgnoresAnIndexThatIsNoLongerThere() {
        var exemptions = BudgetExemptions(of: budget(exclude: [Selector(typeGlob: "*Visitor")]))
        exemptions.remove(at: 4)
        exemptions.update(Selector(module: "App"), at: 4)
        #expect(exemptions.problem(at: 4) == nil)
        #expect(exemptions.selectors.count == 1)
        #expect(exemptions.selectors.first?.typeGlob == "*Visitor")
    }

    // MARK: - Validation

    @Test func itRefusesAnEntryWithNoFacetSet() {
        #expect(BudgetExemptions([Selector()]).problem(at: 0) == .exemptsEverything)
    }

    @Test(arguments: ["*", "**", "***"])
    func itRefusesAGlobThatMatchesEverything(_ pattern: String) {
        #expect(BudgetExemptions([Selector(typeGlob: pattern)]).problem(at: 0) == .exemptsEverything)
        #expect(BudgetExemptions([Selector(module: pattern)]).problem(at: 0) == .exemptsEverything)
    }

    @Test(arguments: [" ", "   ", "\t", "\n"])
    func itRefusesABlankGlob(_ pattern: String) {
        #expect(BudgetExemptions([Selector(typeGlob: pattern)]).problem(at: 0) == .blankPattern)
    }

    @Test(arguments: [" Visitor", "Visitor ", " *Visitor "])
    func itRefusesAGlobPaddedWithWhitespace(_ pattern: String) {
        #expect(BudgetExemptions([Selector(typeGlob: pattern)]).problem(at: 0) == .paddedPattern)
    }

    @Test func itRefusesAGlobLongerThanTheBound() {
        let tooLong = String(repeating: "A", count: BudgetExemptions.maximumPatternLength + 1)
        #expect(BudgetExemptions([Selector(typeGlob: tooLong)]).problem(at: 0) == .patternTooLong)
        let atBound = String(repeating: "A", count: BudgetExemptions.maximumPatternLength)
        #expect(BudgetExemptions([Selector(typeGlob: atBound)]).problem(at: 0) == nil)
    }

    @Test func itAcceptsAnEntryNarrowedByANonGlobFacet() {
        #expect(BudgetExemptions([Selector(stereotype: "entity")]).problem(at: 0) == nil)
        #expect(BudgetExemptions([Selector(kind: .enum)]).problem(at: 0) == nil)
        #expect(BudgetExemptions([Selector(minimumAccess: .public)]).problem(at: 0) == nil)
        let swift = CodeArtifact.SourceLanguage(rawValue: "swift")
        #expect(BudgetExemptions([Selector(language: swift)]).problem(at: 0) == nil)
        #expect(BudgetExemptions([Selector(explicitIDs: ["Loader"])]).problem(at: 0) == nil)
        #expect(BudgetExemptions([Selector(explicitModules: ["App"])]).problem(at: 0) == nil)
    }

    @Test func itRefusesFacetsThatAreSetButStillMatchEverything() {
        #expect(BudgetExemptions([Selector(stereotype: "  ")]).problem(at: 0) == .exemptsEverything)
        #expect(BudgetExemptions([Selector(minMembers: 0)]).problem(at: 0) == .exemptsEverything)
        #expect(BudgetExemptions([Selector(minNesting: 0)]).problem(at: 0) == .exemptsEverything)
        #expect(BudgetExemptions([Selector(explicitIDs: [])]).problem(at: 0) == .exemptsEverything)
        #expect(BudgetExemptions([Selector(minMembers: 1)]).problem(at: 0) == nil)
    }

    @Test func itReportsEachEntryAndBlocksSavingOnAnyOne() {
        let exemptions = BudgetExemptions([Selector(typeGlob: "*Visitor"), Selector()])
        #expect(exemptions.problem(at: 0) == nil)
        #expect(exemptions.problem(at: 1) == .exemptsEverything)
        #expect(!exemptions.isValid)
    }

    // MARK: - Writing back to the budget

    @Test func itWritesBackAndKeepsTheBudgetsOtherFacets() {
        var exemptions = BudgetExemptions(of: budget())
        exemptions.update(Selector(typeGlob: "*Visitor"), at: 0)
        exemptions.add()
        exemptions.update(Selector(module: "Generated"), at: 0)
        let updated = exemptions.applied(to: budget())
        #expect(updated.target.module == "App")
        #expect(updated.metric == .weightedMethods)
        #expect(updated.target.exclude?.count == 1)
        #expect(updated.target.exclude?.first?.module == "Generated")
    }

    @Test func itClearsAnEmptiedListBackToAbsent() {
        var exemptions = BudgetExemptions(of: budget(exclude: [Selector(typeGlob: "*Visitor")]))
        exemptions.remove(at: 0)
        #expect(exemptions.stored == nil)
        #expect(exemptions.applied(to: budget(exclude: [Selector(typeGlob: "*Visitor")])).target.exclude == nil)
    }

    // MARK: - YAML round-trip

    @Test func anExemptionAddedInTheEditorSurvivesAYAMLRoundTrip() throws {
        var exemptions = BudgetExemptions(of: budget())
        exemptions.add()
        exemptions.update(Selector(typeGlob: "*Visitor", stereotype: "entity"), at: 0)
        exemptions.add()
        exemptions.update(Selector(module: "Generated"), at: 1)
        #expect(exemptions.isValid)

        let rules = QualityRules(budgets: [exemptions.applied(to: budget())])
        let yaml = try YAMLEncoder().encode(rules)
        #expect(yaml.contains("exclude"))
        let decoded = try YAMLDecoder().decode(QualityRules.self, from: yaml)

        #expect(decoded == rules)
        let reopened = BudgetExemptions(of: try #require(decoded.budgets.first))
        #expect(reopened == exemptions)
        #expect(reopened.selectors.map(\.typeGlob) == ["*Visitor", nil])
        #expect(reopened.selectors.map(\.module) == [nil, "Generated"])
        #expect(reopened.selectors.first?.stereotype == "entity")
    }

    @Test func aBudgetWithoutExemptionsWritesNoExcludeKey() throws {
        let rules = QualityRules(budgets: [BudgetExemptions(of: budget()).applied(to: budget())])
        let yaml = try YAMLEncoder().encode(rules)
        #expect(!yaml.contains("exclude"))
        let decoded = try YAMLDecoder().decode(QualityRules.self, from: yaml)
        #expect(BudgetExemptions(of: try #require(decoded.budgets.first)).selectors.isEmpty)
    }

    @Test func aHandAuthoredExemptionStillMatchesAfterDecoding() throws {
        let yaml = """
            budgets:
              - metric: weightedMethods
                max: 40
                target:
                  module: App
                  exclude:
                    - typeGlob: "*Visitor"
            """
        let decoded = try YAMLDecoder().decode(QualityRules.self, from: yaml)
        let exemptions = BudgetExemptions(of: try #require(decoded.budgets.first))
        #expect(exemptions.selectors.count == 1)
        #expect(exemptions.isValid)

let target = try #require(decoded.budgets.first).target
        #expect(!target.matchesName("AppVisitor"))
        #expect(target.matchesName("Loader"))
    }
}
