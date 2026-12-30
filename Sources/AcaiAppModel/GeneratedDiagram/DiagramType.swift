import Foundation

public enum DiagramType: String, CaseIterable, Identifiable, Sendable {
    case classDiagram = "class"
    case sequenceDiagram = "sequence"
    case stateDiagram = "state"
    case packageDiagram = "package"
    case callGraph = "callgraph"
    case moduleCoupling = "moduleCoupling"
    case hotspot = "hotspot"

    public var id: String { rawValue }

    /// English, because it seeds persisted diagram names and exported atlas text; the interface shows `title`.
    public var displayName: String {
        switch self {
        case .classDiagram:
            "Class Diagram"
        case .sequenceDiagram:
            "Sequence Diagram"
        case .stateDiagram:
            "State Diagram"
        case .packageDiagram:
            "Package Diagram"
        case .callGraph:
            "Call Graph"
        case .moduleCoupling:
            "Module Coupling"
        case .hotspot:
            "Hotspots"
        }
    }

    /// Whether the diagram selects a changed file's types picked in the compare panel
    /// (`EnvironmentValues.compareChangedFileSelection`).
    public var selectsChangedFileTypes: Bool { self == .classDiagram }

    public var systemImage: String {
        switch self {
        case .classDiagram:
            "rectangle.3.group"
        case .sequenceDiagram:
            "arrow.right.arrow.left"
        case .stateDiagram:
            "circle.hexagonpath"
        case .packageDiagram:
            "shippingbox"
        case .callGraph:
            "point.3.connected.trianglepath.dotted"
        case .moduleCoupling:
            "chart.xyaxis.line"
        case .hotspot:
            "flame"
        }
    }
}
