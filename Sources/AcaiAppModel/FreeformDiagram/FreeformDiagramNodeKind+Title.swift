#if canImport(Darwin)
import Foundation

extension FreeformDiagramNodeKind {
    public var title: LocalizedStringResource {
        switch self {
        case .type(let kind):
            kind.title
        case .state(let kind):
            kind.title
        case .lifeline:
            .appModel("FreeformKind.Lifeline")
        case .callGraphMethod:
            .appModel("FreeformKind.Method")
        case .note:
            .appModel("FreeformKind.Note")
        case .actor:
            .appModel("FreeformKind.Actor")
        case .useCase:
            .appModel("FreeformKind.UseCase")
        case .boundary:
            .appModel("FreeformKind.Boundary")
        case .component:
            .appModel("FreeformKind.Component")
        case .package:
            .appModel("FreeformKind.Package")
        case .deploymentNode:
            .appModel("FreeformKind.DeploymentNode")
        case .database:
            .appModel("FreeformKind.Database")
        case .artifact:
            .appModel("FreeformKind.Artifact")
        case .subsystem:
            .appModel("FreeformKind.Subsystem")
        case .entity:
            .appModel("FreeformKind.Entity")
        case .fragment:
            .appModel("FreeformKind.FragmentOperators")
        }
    }
}

extension FreeformDiagram.Node.Content {
    public var title: LocalizedStringResource {
        switch self {
        case .lifeline(let participant):
            participant.title
        case .fragment:
            .appModel("FreeformKind.Fragment")
        default:
            kind.title
        }
    }
}

extension FreeformDiagramNodeKind.CatalogGroup {
    public var title: LocalizedStringResource {
        switch self {
        case .classDiagram:
            DiagramType.classDiagram.title
        case .sequenceDiagram:
            DiagramType.sequenceDiagram.title
        case .stateDiagram:
            DiagramType.stateDiagram.title
        case .callGraph:
            DiagramType.callGraph.title
        case .useCaseDiagram:
            .appModel("FreeformDiagramNodeKind.CatalogGroup.UseCaseDiagram")
        case .componentDeployment:
            .appModel("FreeformDiagramNodeKind.CatalogGroup.ComponentDeployment")
        case .general:
            .appModel("FreeformDiagramNodeKind.CatalogGroup.General")
        }
    }
}
#endif
