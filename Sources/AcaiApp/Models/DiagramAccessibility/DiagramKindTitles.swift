import Foundation
import AcaiCore

extension Relationship.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .inheritance:
            .app("RelationshipKind.Inheritance")
        case .conformance:
            .app("RelationshipKind.Conformance")
        case .composition:
            .app("RelationshipKind.Composition")
        case .aggregation:
            .app("RelationshipKind.Aggregation")
        case .association:
            .app("RelationshipKind.Association")
        case .dependency:
            .app("RelationshipKind.Dependency")
        case .extension:
            .app("RelationshipKind.Extension")
        case .nesting:
            .app("RelationshipKind.Nesting")
        }
    }
}
