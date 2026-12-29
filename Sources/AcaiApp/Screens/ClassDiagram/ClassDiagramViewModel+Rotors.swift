import CoreGraphics
import AcaiCore
import AcaiRender

extension ClassDiagramViewModel {
    var rotorPlan: DiagramRotorPlan {
        rotorPlanCache.plan { freshRotorPlan }
    }

    private var freshRotorPlan: DiagramRotorPlan {
        let names = nodeNamesByID
        return DiagramRotorPlan(
            elements: nodes.removingDuplicates(by: \.id).compactMap { node in
                nodeRect(for: node.id).map { frame in
                    DiagramRotorPlan.Element(id: node.id, label: node.name, delta: deltaBadge(for: node), frame: frame)
                }
            },
            connections: edges.removingDuplicates(by: \.id).compactMap { edge in
                guard let source = nodeRect(for: edge.sourceID), let target = nodeRect(for: edge.targetID) else {
                    return nil
                }
                return DiagramRotorPlan.Element(
                    connection: edge.rotorID, label: edgeDescription(for: edge, nodeNames: names).summary,
                    delta: deltaStatus(for: edge), from: source, to: target,
                    identifier: edge.accessibilityIdentifier
                )
            },
            groupingBoxes: groupingBoxes.map { box in
                DiagramRotorPlan.Element(id: box.rotorID, label: box.label, delta: nil, frame: box.rect)
            }
        )
    }

    private func edgeDescription(
        for edge: GeneratedDiagramEdge, nodeNames: [String: String]
    ) -> DiagramElementDescription {
        DiagramElementDescription(
            classEdge: edge,
            sourceName: nodeNames[edge.sourceID] ?? edge.sourceID,
            targetName: nodeNames[edge.targetID] ?? edge.targetID,
            delta: deltaStatus(for: edge)
        )
    }
}

extension DiagramLayoutModel.GroupingBox {
    var rotorID: String {
        "diagram.groupingBox.\(id)"
    }
}

extension GeneratedDiagramEdge {
    var rotorID: String {
        "diagram.edge.\(id)"
    }

    var accessibilityIdentifier: String {
        "diagram.edge.\(sourceID)->\(targetID)"
    }
}
