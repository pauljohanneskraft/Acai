#if canImport(Darwin)
import Foundation
import AcaiCore
import AcaiDiagram

extension TypeKind {
    public var title: LocalizedStringResource {
        switch self {
        case .class:
            .appModel("TypeKind.Class")
        case .actor:
            .appModel("TypeKind.Actor")
        case .struct:
            .appModel("TypeKind.Struct")
        case .enum:
            .appModel("TypeKind.Enum")
        case .protocol:
            .appModel("TypeKind.Protocol")
        case .interface:
            .appModel("TypeKind.Interface")
        case .trait:
            .appModel("TypeKind.Trait")
        case .typeAlias:
            .appModel("TypeKind.TypeAlias")
        case .object:
            .appModel("TypeKind.Object")
        case .extension:
            .appModel("TypeKind.Extension")
        case .annotation:
            .appModel("TypeKind.Annotation")
        case .module:
            .appModel("TypeKind.Module")
        case .record:
            .appModel("TypeKind.Record")
        case .mixin:
            .appModel("TypeKind.Mixin")
        }
    }
}

extension StateDiagram.State.Kind {
    public var title: LocalizedStringResource {
        switch self {
        case .initial:
            .appModel("StateKind.Initial")
        case .normal:
            .appModel("StateKind.Normal")
        case .final:
            .appModel("StateKind.Final")
        case .choice:
            .appModel("StateKind.Choice")
        case .fork:
            .appModel("StateKind.Fork")
        case .join:
            .appModel("StateKind.Join")
        case .composite:
            .appModel("StateKind.Composite")
        }
    }
}

extension SequenceDiagram.Participant.Kind {
    public var title: LocalizedStringResource {
        switch self {
        case .actor:
            .appModel("ParticipantKind.Actor")
        case .object:
            .appModel("ParticipantKind.Object")
        case .boundary:
            .appModel("ParticipantKind.Boundary")
        case .control:
            .appModel("ParticipantKind.Control")
        case .entity:
            .appModel("ParticipantKind.Entity")
        case .database:
            .appModel("ParticipantKind.Database")
        }
    }
}
#endif
