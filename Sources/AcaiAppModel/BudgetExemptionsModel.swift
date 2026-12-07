import Foundation
import AcaiQuality

/// A metric budget's `exclude` carve-outs as the editor works with them: the list a form shows, the
/// problem that stops an entry being saved, and the `[Selector]?` a rules file stores.
public struct BudgetExemptions: Sendable, Equatable {

    /// Why an exemption cannot be saved. Spelled as cases rather than text because `AcaiAppModel` is
    /// shared with the widget and holds no localized strings.
    public enum Problem: Sendable, Equatable, CaseIterable {
        /// Every facet is absent or matches everything, so the carve-out removes every node from the
        /// budget and the budget stops reporting — indistinguishable from deleting it.
        case exemptsEverything
        /// A pattern holding only whitespace: it names nothing and matches nothing.
        case blankPattern
        /// A pattern padded with whitespace, which no type or module name carries.
        case paddedPattern
        /// A pattern longer than ``BudgetExemptions/maximumPatternLength``.
        case patternTooLong
    }

    /// Bounds a pattern so a pasted file or a runaway paste cannot be stored as a selector.
    public static let maximumPatternLength = 200

    public var selectors: [Selector]

    public init(_ selectors: [Selector] = []) {
        self.selectors = selectors
    }

    public init(of budget: MetricBudget) {
        self.init(budget.target.exclude ?? [])
    }

    /// Appends an entry with no facet set. It reads as `exemptsEverything` until the user fills one
    /// in, which is what keeps a half-written row from being saved.
    public mutating func add() {
        selectors.append(Selector())
    }

    public mutating func remove(at index: Int) {
        guard selectors.indices.contains(index) else { return }
        selectors.remove(at: index)
    }

    public mutating func update(_ selector: Selector, at index: Int) {
        guard selectors.indices.contains(index) else { return }
        selectors[index] = selector
    }

    public func problem(at index: Int) -> Problem? {
        guard let selector = selectors.indices.contains(index) ? selectors[index] : nil else { return nil }
        return ExemptionCheck(selector: selector).problem
    }

    public var isValid: Bool {
        selectors.indices.allSatisfy { problem(at: $0) == nil }
    }

    /// What the rules file stores: an emptied list goes back to absent, so a budget that never had
    /// exemptions round-trips without gaining an empty `exclude` key.
    public var stored: [Selector]? {
        selectors.isEmpty ? nil : selectors
    }

    public func applied(to budget: MetricBudget) -> MetricBudget {
        var updated = budget
        updated.target.exclude = stored
        return updated
    }
}

/// One exemption's validity, facet by facet.
private struct ExemptionCheck {
    let selector: Selector

    var problem: BudgetExemptions.Problem? {
        for pattern in [selector.module, selector.typeGlob].compactMap({ $0 }) {
            if let problem = patternProblem(pattern) { return problem }
        }
        return narrows ? nil : .exemptsEverything
    }

    private func patternProblem(_ pattern: String) -> BudgetExemptions.Problem? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .blankPattern }
        if trimmed != pattern { return .paddedPattern }
        if pattern.count > BudgetExemptions.maximumPatternLength { return .patternTooLong }
        return nil
    }

    /// Whether any facet actually narrows the carve-out. An all-`*` glob, a blank name, a zero
    /// minimum and an absent facet all match every node, so none of them narrows anything.
    private var narrows: Bool {
        narrowingPattern(selector.module) || narrowingPattern(selector.typeGlob)
            || narrowingName(selector.stereotype) || narrowingName(selector.annotation)
            || selector.kind != nil || selector.language != nil || selector.minimumAccess != nil
            || (selector.minMembers ?? 0) > 0 || (selector.minNesting ?? 0) > 0
            || selector.explicitIDs?.isEmpty == false || selector.explicitModules?.isEmpty == false
    }

    private func narrowingPattern(_ pattern: String?) -> Bool {
        guard let pattern, !pattern.isEmpty else { return false }
        return pattern.contains { $0 != "*" }
    }

    private func narrowingName(_ name: String?) -> Bool {
        guard let name else { return false }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

extension QualityRules {
    /// The editor's save gate: a half-written or everything-matching carve-out must be fixed or
    /// deleted before the rules can be written, rather than silently disabling its budget.
    public var budgetExemptionsAreValid: Bool {
        budgets.allSatisfy { BudgetExemptions(of: $0).isValid }
    }
}
