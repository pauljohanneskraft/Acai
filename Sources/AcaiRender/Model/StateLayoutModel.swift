import CoreGraphics
import Foundation
import AcaiCore
import AcaiDiagram

/// Computes node frames and edge routes for a `StateDiagram` via the shared
/// `SugiyamaLayoutEngine`. Only node sizing and edge labels are state-specific.
public struct StateLayoutModel: Sendable {

    public struct NodeFrame: Identifiable, Sendable {
        public let id: String
        public let state: StateDiagram.State
        public let rect: CGRect
    }

    public struct EdgeLayout: Identifiable, Sendable {
        public let id: Int
        public let from: String
        public let to: String
        public let label: String?
    }

    public let nodes: [NodeFrame]
    public let edges: [EdgeLayout]
    public let contentSize: CGSize

    private let framesByID: [String: CGRect]
    private let diagram: StateDiagram
    private let placement: DirectedGraphPlacement

    public init(diagram: StateDiagram, positionOverrides: [String: CGPoint] = [:]) {
        // `LayerAssignment` puts inheritance *targets* in the top layer, so transitions are fed
        // reversed (origin state as "parent"), putting the initial pseudo-state at the top.
        let placement = DirectedGraphPlacement(
            nodeSizes: diagram.states.map { ($0.id, Self.estimatedSize(for: $0)) },
            edges: diagram.transitions.map { ($0.to, $0.from) }
        )
        self.init(diagram: diagram, placement: placement, positionOverrides: positionOverrides)
    }

    private init(diagram: StateDiagram, placement: DirectedGraphPlacement, positionOverrides: [String: CGPoint]) {
        let layout = DirectedGraphLayout(placement: placement, positionOverrides: positionOverrides)
        self.diagram = diagram
        self.placement = placement
        framesByID = layout.framesByID
        contentSize = layout.contentSize
        nodes = diagram.states.map { NodeFrame(id: $0.id, state: $0, rect: layout.framesByID[$0.id] ?? .zero) }
        edges = diagram.transitions.enumerated().map { index, transition in
            EdgeLayout(id: index, from: transition.from, to: transition.to, label: transition.label)
        }
    }

    /// Reuses this layout's engine pass, so only the overrides and normalisation are recomputed.
    public func applying(positionOverrides: [String: CGPoint]) -> StateLayoutModel {
        StateLayoutModel(diagram: diagram, placement: placement, positionOverrides: positionOverrides)
    }

    public func frame(for id: String) -> CGRect? {
        framesByID[id]
    }

    public static func estimatedSize(for state: StateDiagram.State) -> CGSize {
        switch state.kind {
        case .initial:
            return CGSize(width: 24, height: 24)
        case .final:
            return CGSize(width: 30, height: 30)
        case .choice:
            return CGSize(width: 44, height: 44)
        case .fork, .join:
            return CGSize(width: 80, height: 10)
        case .normal, .composite:
            let actionLines = [state.entryAction, state.exitAction, state.doActivity]
                .compactMap { $0 }.count
            let width = max(80, CGFloat(state.name.count) * 7.5 + 28)
            let height = 40 + CGFloat(actionLines) * 14
            return CGSize(width: width, height: height)
        }
    }
}
