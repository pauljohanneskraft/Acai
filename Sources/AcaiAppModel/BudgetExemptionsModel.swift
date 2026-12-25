import Foundation
import AcaiQuality

public struct BudgetExemptions: Sendable, Equatable {

    /// Cases, not text: `AcaiAppModel` holds no localized strings.
    public enum Problem: Sendable, Equatable, CaseIterable {
        case exemptsEverything
        case blankPattern
        case paddedPattern
        case patternTooLong
        /// A module-scoped budget consults only an exemption's module facets and ignores the rest.
        case notModuleOnly
    }

    public static let maximumPatternLength = 200

    public var selectors: [AcaiQuality.Selector]
    public let metric: MetricBudget.Metric

    public init(_ selectors: [AcaiQuality.Selector] = [], metric: MetricBudget.Metric) {
        self.selectors = selectors
        self.metric = metric
    }

    public init(of budget: MetricBudget) {
        self.init(budget.target.exclude ?? [], metric: budget.metric)
    }

    /// The new entry has no facet set, so it is refused until it is filled in.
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
        return ExemptionCheck(selector: selector, isModuleScoped: metric.isModuleScoped).problem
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

private struct ExemptionCheck {
    let selector: AcaiQuality.Selector
    let isModuleScoped: Bool

    var problem: BudgetExemptions.Problem? {
        for name in [selector.module, selector.typeGlob, selector.stereotype].compactMap({ $0 }) {
            if let problem = nameProblem(name) { return problem }
        }
        if let annotation = selector.annotation, let problem = nameProblem(annotation.trimmed) { return problem }
        if isModuleScoped {
            if !selector.namesModules || selector.setsTypeFacets { return .notModuleOnly }
            return selector.excludesEveryModule ? .exemptsEverything : nil
        }
        return selector.excludesEveryType ? .exemptsEverything : nil
    }

    private func nameProblem(_ name: String) -> BudgetExemptions.Problem? {
        let trimmed = name.trimmed
        if trimmed.isEmpty { return .blankPattern }
        if trimmed != name { return .paddedPattern }
        if name.count > BudgetExemptions.maximumPatternLength { return .patternTooLong }
        return nil
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension QualityRules {
    public var budgetExemptionsAreValid: Bool {
        budgets.allSatisfy { BudgetExemptions(of: $0).isValid }
    }
}
