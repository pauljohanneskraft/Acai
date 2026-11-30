import AcaiCore

/// A declarative description of the intended architecture and code quality, validated against the
/// relationship graph and metrics to turn design intent into an executable contract. Decoded from a
/// YAML rules file (`quality.yml`).
///
/// Rule kinds: forbidden dependencies, dependency cycles, metric budgets (which subsume the code
/// smells), ordered layers, stereotype contracts, and — given a `--baseline` — expected metric
/// movements.
public struct QualityRules: Codable, Equatable, Sendable {
    public var forbidden: [DependencyRule]
    public var cycles: CycleRule?
    public var budgets: [MetricBudget]
    public var layers: LayerRule?
    public var contracts: [StereotypeContract]
    /// Only evaluated when the caller supplies a baseline artifact (e.g. the CLI's `--baseline`) — see
    /// `QualityEvaluator.evaluate(_:baseline:)`.
    public var movements: [MetricMovement]

    /// `false` (the default) drops each language's generated types before metrics/smells/cycles are
    /// evaluated. Spelled as the CLI's `--include-generated` and the MCP `includeGenerated` are.
    public var includeGenerated: Bool

    public init(
        forbidden: [DependencyRule] = [],
        cycles: CycleRule? = nil,
        budgets: [MetricBudget] = [],
        layers: LayerRule? = nil,
        contracts: [StereotypeContract] = [],
        movements: [MetricMovement] = [],
        includeGenerated: Bool = false
    ) {
        self.forbidden = forbidden
        self.cycles = cycles
        self.budgets = budgets
        self.layers = layers
        self.contracts = contracts
        self.movements = movements
        self.includeGenerated = includeGenerated
    }

    /// A rules file may omit any section it doesn't use (an absent `forbidden`/`budgets` is empty,
    /// not a decoding error), but a key this schema doesn't name is an error rather than a silent drop.
    public init(from decoder: any Decoder) throws {
        try decoder.rejectingTopLevelKeys(outside: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        forbidden = try container.decodeIfPresent([DependencyRule].self, forKey: .forbidden) ?? []
        cycles = try container.decodeIfPresent(CycleRule.self, forKey: .cycles)
        budgets = try container.decodeIfPresent([MetricBudget].self, forKey: .budgets) ?? []
        layers = try container.decodeIfPresent(LayerRule.self, forKey: .layers)
        contracts = try container.decodeIfPresent([StereotypeContract].self, forKey: .contracts) ?? []
        movements = try container.decodeIfPresent([MetricMovement].self, forKey: .movements) ?? []
        includeGenerated = try container.decodeIfPresent(Bool.self, forKey: .includeGenerated) ?? false
    }

    /// The number of distinct rules evaluated — reported so a passing run still proves it checked
    /// something (an empty rules file is not silently "passing meaningfully").
    public var ruleCount: Int {
        forbidden.count + (cycles == nil ? 0 : 1) + budgets.count + (layers == nil ? 0 : 1)
            + contracts.count + movements.count
    }

    /// Applied when a project runs the quality check without its own `quality.yml`, so a no-config
    /// `acai quality` still flags god classes, feature envy, long parameter lists, low cohesion, and
    /// the like out of the box.
    public static let defaultQuality = QualityRules(budgets: MetricBudget.defaultSmellBudgets)

    enum CodingKeys: String, CodingKey, CaseIterable {
        case forbidden, cycles, budgets, layers, contracts, movements, includeGenerated
    }
}

private extension Decoder {
    /// Names every key the schema doesn't, so a renamed or misspelled section fails instead of being dropped.
    func rejectingTopLevelKeys<Key: CodingKey & CaseIterable>(outside known: Key.Type) throws {
        let recognised = Set(Key.allCases.map(\.stringValue))
        let unknown = try container(keyedBy: AnyRulesKey.self).allKeys
            .map(\.stringValue)
            .filter { !recognised.contains($0) }
            .sorted()
        guard unknown.isEmpty else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: codingPath,
                debugDescription: "unrecognised key(s) "
                    + unknown.map { "'\($0)'" }.joined(separator: ", ")
                    + ". The rules file accepts: " + recognised.sorted().joined(separator: ", ") + "."))
        }
    }
}

/// Reads whichever keys a container holds, so the unrecognised ones can be named back to the author.
private struct AnyRulesKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}
