import Foundation
import AcaiCore
import AcaiDiagram
import AcaiQuality

public struct GeneratedDiagram: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID = UUID()
    public var name: String
    /// `true` once the user has manually renamed the diagram. While `false`, the name is kept in
    /// sync with the configuration (see `autoName(codebaseName:)`); a manual rename freezes it.
    public var isNameUserDefined: Bool = false
    /// The diagram's type together with its type-specific configuration. A single enum carries
    /// both the kind and its settings, so each new configurable type adds exactly one case here
    /// instead of a separate optional property per type.
    public var content: Content
    public var codebaseID: UUID
    /// When set, the diagram renders in delta mode: the working-tree analysis is compared against
    /// its source at this git revision and added/removed/changed elements are colour-coded.
    /// `nil` renders normally.
    ///
    /// When `comparisonBaseRef` is also set (a pull-request comparison), this instead names the
    /// "new" side — the PR's head — and both sides are historical revisions rather than one
    /// revision vs. the live working tree.
    public var comparisonGitRef: String?
    /// The PR's base branch for a pull-request comparison — `comparisonGitRef`'s "old" side is
    /// resolved as their merge-base (three-dot semantics), not this branch's own tip. `nil` for the
    /// two pre-existing modes (one ref vs. the live working tree).
    public var comparisonBaseRef: String?
    /// Selector filter for a package diagram — kept as a sibling field (rather than folded into
    /// `content`'s `.packageDiagram` case, which carries no payload today) so already-persisted
    /// diagrams keep decoding under `Content`'s synthesized `Codable`: adding an associated value
    /// to an existing no-payload case would change that case's JSON shape. `nil` (the default)
    /// shows every module, identical to behavior before this existed.
    public var packageDiagramFilter: AcaiQuality.Selector?
    /// Selector filter for a call graph — same rationale as `packageDiagramFilter`: kept outside
    /// `content` so `.callGraph(CallGraphScope)`'s existing JSON shape never changes.
    public var callGraphFilter: AcaiQuality.Selector?
    public var nodePositions: [String: NodePosition] = [:]
    public var nodeSizes: [String: NodeSize] = [:]
    public var canvasScale: Double = 1.0
    public var canvasOffsetX: Double = 0
    public var canvasOffsetY: Double = 0
    public var createdDate: Date = Date()
    public var lastModified: Date = Date()

    public init(
        id: UUID = UUID(), name: String, isNameUserDefined: Bool = false, content: Content, codebaseID: UUID,
        comparisonGitRef: String? = nil, comparisonBaseRef: String? = nil,
        packageDiagramFilter: AcaiQuality.Selector? = nil, callGraphFilter: AcaiQuality.Selector? = nil,
        nodePositions: [String: NodePosition] = [:], nodeSizes: [String: NodeSize] = [:], canvasScale: Double = 1.0,
        canvasOffsetX: Double = 0, canvasOffsetY: Double = 0, createdDate: Date = Date(),
        lastModified: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isNameUserDefined = isNameUserDefined
        self.content = content
        self.codebaseID = codebaseID
        self.comparisonGitRef = comparisonGitRef
        self.comparisonBaseRef = comparisonBaseRef
        self.packageDiagramFilter = packageDiagramFilter
        self.callGraphFilter = callGraphFilter
        self.nodePositions = nodePositions
        self.nodeSizes = nodeSizes
        self.canvasScale = canvasScale
        self.canvasOffsetX = canvasOffsetX
        self.canvasOffsetY = canvasOffsetY
        self.createdDate = createdDate
        self.lastModified = lastModified
    }
}

extension GeneratedDiagram {
    public enum Content: Codable, Hashable, Sendable {
        case classDiagram(ClassDiagramConfiguration)
        case sequenceDiagram(SequenceDiagramConfiguration)
        /// `nil` = not configured yet (the diagram exists but its state-variable spec
        /// has not been chosen). A configured diagram carries its `StateDiagramConfiguration`.
        case stateDiagram(StateDiagramConfiguration?)
        case packageDiagram
        /// The call graph's scope (which methods are treated as callers). Defaults to the whole
        /// codebase; carried so a future scope picker can persist a type/module focus.
        case callGraph(CallGraphScope)
        /// Every module plotted on the Abstractness-vs-Instability chart. No configuration — it
        /// always covers every module `CodeMetrics.ModuleCoupling` reports, like `.packageDiagram`.
        case moduleCoupling
        /// Churn × complexity scatter. No configuration, for the same reason as `.moduleCoupling`.
        case hotspot

        public init(type: DiagramType) {
            switch type {
            case .classDiagram:
                self = .classDiagram(.init())
            case .sequenceDiagram:
                self = .sequenceDiagram(.init(entryTypeName: "", entryMethodName: ""))
            case .stateDiagram:
                self = .stateDiagram(nil)
            case .packageDiagram:
                self = .packageDiagram
            case .callGraph:
                self = .callGraph(.wholeCodebase)
            case .moduleCoupling:
                self = .moduleCoupling
            case .hotspot:
                self = .hotspot
            }
        }

        public var type: DiagramType {
            switch self {
            case .classDiagram:
                .classDiagram
            case .sequenceDiagram:
                .sequenceDiagram
            case .stateDiagram:
                .stateDiagram
            case .packageDiagram:
                .packageDiagram
            case .callGraph:
                .callGraph
            case .moduleCoupling:
                .moduleCoupling
            case .hotspot:
                .hotspot
            }
        }
    }

    public var type: DiagramType { content.type }

    /// The name derived from the diagram's configuration, e.g. `"MyApp — Sequence: Foo.bar"`.
    /// Used while `isNameUserDefined` is `false` so the name tracks configuration changes.
    /// `artifact` names a state diagram's type as the app shows it rather than by its id.
    public func autoName(codebaseName: String, artifact: CodeArtifact? = nil) -> String {
        let prefix = codebaseName.isEmpty ? "" : "\(codebaseName) — "
        switch content {
        case .sequenceDiagram(let config):
            // A top-level-function entry has an empty type name; show just the function.
            let entry = config.entryTypeName.isEmpty
                ? config.entryMethodName
                : "\(config.entryTypeName).\(config.entryMethodName)"
            return "\(prefix)Sequence: \(entry)"
        case .stateDiagram(let config?):
            let typeName = config.typeName.map { artifact?.typeDisplayNames.name(forID: $0) ?? $0 }
            let variable = typeName.map { "\($0).\(config.variableName)" } ?? config.variableName
            return "\(prefix)State: \(variable)"
        case .callGraph(let scope):
            switch scope {
            case .wholeCodebase:
                return "\(prefix)Call Graph"
            case .type(let name):
                return "\(prefix)Call Graph: \(name)"
            case .module(let name):
                return "\(prefix)Call Graph: \(name)"
            }
        default:
            return "\(prefix)\(content.type.displayName)"
        }
    }

    public var classConfiguration: ClassDiagramConfiguration? {
        get {
            if case .classDiagram(let config) = content { config } else { nil }
        }
        set {
            if let newValue, case .classDiagram = content { content = .classDiagram(newValue) }
        }
    }

    public var sequenceConfiguration: SequenceDiagramConfiguration? {
        get {
            if case .sequenceDiagram(let config) = content { config } else { nil }
        }
        set {
            if let newValue, case .sequenceDiagram = content { content = .sequenceDiagram(newValue) }
        }
    }

    public var stateConfiguration: StateDiagramConfiguration? {
        get {
            if case .stateDiagram(let config) = content { config } else { nil }
        }
        set {
            if case .stateDiagram = content { content = .stateDiagram(newValue) }
        }
    }

    public var callGraphScope: CallGraphScope? {
        get {
            if case .callGraph(let scope) = content { scope } else { nil }
        }
        set {
            if let newValue, case .callGraph = content { content = .callGraph(newValue) }
        }
    }
}

extension GeneratedDiagram {
    public struct NodePosition: Codable, Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        public init(point: CGPoint) {
            self.x = Double(point.x)
            self.y = Double(point.y)
        }

        public var cgPoint: CGPoint {
            CGPoint(x: x, y: y)
        }
    }
}

extension GeneratedDiagram {
    public struct NodeSize: Codable, Hashable, Sendable {
        public var width: Double
        public var height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }

        public init(size: CGSize) {
            self.width = Double(size.width)
            self.height = Double(size.height)
        }

        public var cgSize: CGSize {
            CGSize(width: width, height: height)
        }
    }
}
