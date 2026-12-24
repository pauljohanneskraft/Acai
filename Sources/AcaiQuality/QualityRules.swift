import AcaiCore
import Foundation

/// A declarative description of the intended architecture and code quality, validated against the
/// relationship graph and metrics to turn design intent into an executable contract. Decoded from a
/// YAML rules file (`quality.yml`).
///
/// Rule kinds: forbidden dependencies, dependency cycles, metric budgets (which subsume the code
/// smells), ordered layers, stereotype contracts, and — given a `--baseline` — expected metric
/// movements.
public struct QualityRules: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    /// Absent from a file this reads as a fixed `1`, never `currentVersion`: a rules file is hand-written.
    public var version: Int
    public var forbidden: [DependencyRule]
    public var cycles: CycleRule?
    public var budgets: [MetricBudget]
    public var layers: LayerRule?
    public var contracts: [StereotypeContract]
    /// Only evaluated when the caller supplies a baseline artifact (e.g. the CLI's `--baseline`) — see
    /// `QualityEvaluator.evaluate(_:baseline:)`.
    public var movements: [MetricMovement]

    /// `false` (the default) drops each language's generated types before metrics/smells/cycles are
    /// evaluated. Mirrors the CLI's `--include-generated` / MCP `includeGenerated` for the tools that
    /// aren't rules-file driven.
    public var includeGeneratedTypes: Bool

    private enum CodingKeys: String, CodingKey {
        case version, forbidden, cycles, budgets, layers, contracts, movements, includeGeneratedTypes
    }

    public init(
        version: Int = QualityRules.currentVersion,
        forbidden: [DependencyRule] = [],
        cycles: CycleRule? = nil,
        budgets: [MetricBudget] = [],
        layers: LayerRule? = nil,
        contracts: [StereotypeContract] = [],
        movements: [MetricMovement] = [],
        includeGeneratedTypes: Bool = false
    ) {
        self.version = version
        self.forbidden = forbidden
        self.cycles = cycles
        self.budgets = budgets
        self.layers = layers
        self.contracts = contracts
        self.movements = movements
        self.includeGeneratedTypes = includeGeneratedTypes
    }

    /// A rules file may omit any section it doesn't use (an absent `forbidden`/`budgets` is empty,
    /// not a decoding error).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard (1...QualityRules.currentVersion).contains(version) else {
            throw UnsupportedRulesVersion(found: version, supported: QualityRules.currentVersion)
        }
        forbidden = try container.decodeIfPresent([DependencyRule].self, forKey: .forbidden) ?? []
        cycles = try container.decodeIfPresent(CycleRule.self, forKey: .cycles)
        budgets = try container.decodeIfPresent([MetricBudget].self, forKey: .budgets) ?? []
        layers = try container.decodeIfPresent(LayerRule.self, forKey: .layers)
        contracts = try container.decodeIfPresent([StereotypeContract].self, forKey: .contracts) ?? []
        movements = try container.decodeIfPresent([MetricMovement].self, forKey: .movements) ?? []
        includeGeneratedTypes = try container.decodeIfPresent(Bool.self, forKey: .includeGeneratedTypes) ?? false
    }

    /// Writes `currentVersion`, not the version read: a saved file is in the format this build writes.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(QualityRules.currentVersion, forKey: .version)
        try container.encode(forbidden, forKey: .forbidden)
        try container.encodeIfPresent(cycles, forKey: .cycles)
        try container.encode(budgets, forKey: .budgets)
        try container.encodeIfPresent(layers, forKey: .layers)
        try container.encode(contracts, forKey: .contracts)
        try container.encode(movements, forKey: .movements)
        try container.encode(includeGeneratedTypes, forKey: .includeGeneratedTypes)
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
}

public struct UnsupportedRulesVersion: Error, LocalizedError, CustomStringConvertible, Equatable, Sendable {
    public let found: Int
    public let supported: Int

    public init(found: Int, supported: Int) {
        self.found = found
        self.supported = supported
    }

    /// Recovers the refusal from the `DecodingError` a YAML decoder rewraps a thrown error in.
    public init?(unwrapping error: any Error) {
        if let refusal = error as? UnsupportedRulesVersion {
            self = refusal
            return
        }
        guard case .dataCorrupted(let context)? = error as? DecodingError,
              let underlying = context.underlyingError,
              let refusal = UnsupportedRulesVersion(unwrapping: underlying)
        else { return nil }
        self = refusal
    }

    public var description: String {
        guard found >= 1 else {
            return "Rules file format version \(found) is not a valid version: versions start at 1."
                + " Set `version` to \(supported) or remove the key."
        }
        return "Rules file format version \(found) is newer than the supported version \(supported)."
            + " Update Açaí to read this file."
    }

    public var errorDescription: String? { description }
}
