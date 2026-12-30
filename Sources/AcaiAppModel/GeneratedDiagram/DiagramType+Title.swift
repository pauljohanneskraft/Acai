#if canImport(Darwin)
import Foundation

extension DiagramType {
    public var title: LocalizedStringResource {
        switch self {
        case .classDiagram:
            .appModel("DiagramType.ClassDiagram")
        case .sequenceDiagram:
            .appModel("DiagramType.SequenceDiagram")
        case .stateDiagram:
            .appModel("DiagramType.StateDiagram")
        case .packageDiagram:
            .appModel("DiagramType.PackageDiagram")
        case .callGraph:
            .appModel("DiagramType.CallGraph")
        case .moduleCoupling:
            .appModel("DiagramType.ModuleCoupling")
        case .hotspot:
            .appModel("DiagramType.Hotspots")
        }
    }
}
#endif
