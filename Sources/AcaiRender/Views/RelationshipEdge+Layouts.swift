import SwiftUI

extension CallGraphLayoutModel {
    public func relationshipEdge(for edge: EdgeLayout, strokeColor: Color?) -> RelationshipEdge? {
        guard let source = frame(for: edge.from), let target = frame(for: edge.to) else { return nil }
        return RelationshipEdge(
            kind: .dependency, sourceRect: source, targetRect: target, weight: edge.weight, strokeColor: strokeColor)
    }
}

extension PackageLayoutModel {
    public func relationshipEdge(for edge: EdgeLayout, strokeColor: Color?) -> RelationshipEdge? {
        guard let source = frame(for: edge.from), let target = frame(for: edge.to) else { return nil }
        return RelationshipEdge(
            kind: .dependency, sourceRect: source, targetRect: target, weight: edge.weight, strokeColor: strokeColor)
    }
}

extension StateLayoutModel {
    public func relationshipEdge(for edge: EdgeLayout, strokeColor: Color?) -> RelationshipEdge? {
        guard let source = frame(for: edge.from), let target = frame(for: edge.to) else { return nil }
        return RelationshipEdge(
            kind: .association, sourceRect: source, targetRect: target, label: edge.label, strokeColor: strokeColor)
    }
}
