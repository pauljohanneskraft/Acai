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

    private func problem(_ selector: Selector, on metric: MetricBudget.Metric = .weightedMethods)
        -> BudgetExemptions.Problem? {
        BudgetExemptions([selector], metric: metric).problem(at: 0)
    }

    @Test func itRefusesAnEntryWithNoFacetSet() {
        #expect(problem(Selector()) == .exemptsEverything)
    }

    @Test(arguments: ["*", "**", "***", "?*", "*?", "*?*"])
    func itRefusesAGlobThatMatchesEveryName(_ pattern: String) {
        #expect(problem(Selector(typeGlob: pattern)) == .exemptsEverything)
        #expect(problem(Selector(module: pattern)) == .exemptsEverything)
        #expect(problem(Selector(module: pattern), on: .distance) == .exemptsEverything)
    }

    @Test(arguments: ["?", "??*", "x*", "*Visitor"])
    func itAcceptsAGlobThatMissesSomeName(_ pattern: String) {
        #expect(problem(Selector(typeGlob: pattern)) == nil)
        #expect(problem(Selector(module: pattern), on: .distance) == nil)
    }

    @Test(arguments: [" ", "   ", "\t", "\n"])
    func itRefusesABlankName(_ pattern: String) {
        #expect(problem(Selector(typeGlob: pattern)) == .blankPattern)
        #expect(problem(Selector(stereotype: pattern)) == .blankPattern)
        #expect(problem(Selector(annotation: pattern)) == .blankPattern)
    }

    @Test(arguments: [" Visitor", "Visitor ", " *Visitor "])
    func itRefusesANamePaddedWithWhitespace(_ pattern: String) {
        #expect(problem(Selector(typeGlob: pattern)) == .paddedPattern)
        #expect(problem(Selector(stereotype: pattern)) == .paddedPattern)
    }

    @Test func itAcceptsAnAnnotationPaddedWithWhitespaceBecauseMatchingTrimsIt() {
        #expect(problem(Selector(annotation: " Entity ")) == nil)
    }

    @Test func itRefusesAGlobLongerThanTheBound() {
        let tooLong = String(repeating: "A", count: BudgetExemptions.maximumPatternLength + 1)
        #expect(problem(Selector(typeGlob: tooLong)) == .patternTooLong)
        let atBound = String(repeating: "A", count: BudgetExemptions.maximumPatternLength)
        #expect(problem(Selector(typeGlob: atBound)) == nil)
    }

    @Test func itAcceptsAnEntryNarrowedByANonGlobFacet() {
        #expect(problem(Selector(stereotype: "entity")) == nil)
        #expect(problem(Selector(kind: .enum)) == nil)
        #expect(problem(Selector(minimumAccess: .public)) == nil)
        #expect(problem(Selector(minimumAccess: .filePrivate)) == nil)
        #expect(problem(Selector(language: CodeArtifact.SourceLanguage(rawValue: "swift"))) == nil)
        #expect(problem(Selector(minMembers: 1)) == nil)
        #expect(problem(Selector(explicitIDs: ["Loader"])) == nil)
    }

    @Test func itRefusesFacetsThatAreSetButStillMatchEveryType() {
        #expect(problem(Selector(minimumAccess: .private)) == .exemptsEverything)
        #expect(problem(Selector(minMembers: 0)) == .exemptsEverything)
        #expect(problem(Selector(minNesting: 0)) == .exemptsEverything)
        #expect(problem(Selector(explicitModules: ["App"])) == .exemptsEverything)
    }

    @Test func itDoesNotCallAnEmptyIDSetEverything() {
        #expect(problem(Selector(explicitIDs: [])) == nil)
    }

    @Test func itReportsEachEntryAndBlocksSavingOnAnyOne() {
        let exemptions = BudgetExemptions([Selector(typeGlob: "*Visitor"), Selector()], metric: .weightedMethods)
        #expect(exemptions.problem(at: 0) == nil)
        #expect(exemptions.problem(at: 1) == .exemptsEverything)
        #expect(!exemptions.isValid)
    }

    // MARK: - Module-scoped budgets

    @Test func aModuleBudgetAcceptsAnExemptionNamingOnlyModules() {
        #expect(problem(Selector(module: "Generated*"), on: .distance) == nil)
        #expect(problem(Selector(explicitModules: ["App"]), on: .instability) == nil)
    }

    @Test func aModuleBudgetRefusesAnExemptionTheEngineWouldIgnoreOrWiden() {
        #expect(problem(Selector(), on: .distance) == .notModuleOnly)
        #expect(problem(Selector(typeGlob: "*Visitor"), on: .distance) == .notModuleOnly)
        #expect(problem(Selector(module: "App", typeGlob: "*Visitor"), on: .distance) == .notModuleOnly)
        #expect(problem(Selector(module: "App", minMembers: 3), on: .publicApiSurface) == .notModuleOnly)
    }

    @Test func switchingTheMetricToAModuleMetricRevalidatesExistingEntries() {
        var budget = budget(exclude: [Selector(typeGlob: "*Visitor")])
        #expect(BudgetExemptions(of: budget).isValid)
        budget.metric = .distance
        #expect(BudgetExemptions(of: budget).problem(at: 0) == .notModuleOnly)
        #expect(!QualityRules(budgets: [budget]).budgetExemptionsAreValid)
    }

    @Test func theRefusalAgreesWithTheEngine() {
        let types = Selector(exclude: [Selector(typeGlob: "*Visitor")])
        #expect(types.matchesModule(named: "App"))
        let mixed = Selector(exclude: [Selector(module: "App", typeGlob: "*Visitor")])
        #expect(!mixed.matchesModule(named: "App"))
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

    @Test func aHandAuthoredExemptionStillExcludesItsTypeNameAfterDecoding() throws {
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
