import Foundation
import AcaiQuality

/// A metric budget's `exclude` carve-outs, as the editor shows, validates and stores them.
public struct BudgetExemptions: Sendable, Equatable {

    /// Why an exemption cannot be saved — cases, not text: `AcaiAppModel` holds no localized strings.
    public enum Problem: Sendable, Equatable, CaseIterable {
        /// Nothing narrows the carve-out, so it removes every node and its budget stops reporting.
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

    public var selectors: [AcaiQuality.Selector]

    public init(_ selectors: [AcaiQuality.Selector] = []) {
        self.selectors = selectors
    }

    public init(of budget: MetricBudget) {
        self.init(budget.target.exclude ?? [])
    }

    /// Appends an entry with no facet set, which reads as `exemptsEverything` until it is filled in.
    public mutating func add() {
        selectors.append(AcaiQuality.Selector())
    }

    public mutating func remove(at index: Int) {
        guard selectors.indices.contains(index) else { return }
        selectors.remove(at: index)
    }

    public mutating func update(_ selector: AcaiQuality.Selector, at index: Int) {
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

    /// An emptied list goes back to absent, so a budget without exemptions gains no `exclude` key.
    public var stored: [AcaiQuality.Selector]? {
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
    let selector: AcaiQuality.Selector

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

    /// An all-`*` glob, a blank name, a zero minimum and an absent facet all match every node.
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
    /// The editor's save gate: an everything-matching carve-out must be fixed or deleted first.
    public var budgetExemptionsAreValid: Bool {
        budgets.allSatisfy { BudgetExemptions(of: $0).isValid }
    }
}
