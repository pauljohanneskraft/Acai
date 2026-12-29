import SwiftUI
import AcaiCore

/// One edge's geometry and styling, shared by the live canvas and the image exports.
public struct RelationshipEdge: Equatable, Sendable {
    public let kind: Relationship.Kind
    public let sourceRect: CGRect
    public let targetRect: CGRect
    /// Drawn beside the line's midpoint, e.g. a state transition's `event [guard] / action`.
    let label: String?
    /// Multiplicity drawn near the tail, e.g. `1` / `*` / `0..1`.
    let sourceLabel: String?
    /// Multiplicity drawn near the head.
    let targetLabel: String?
    /// Call sites or references the edge stands for; a heavier edge is drawn thicker.
    let weight: Int
    /// Wins over `palette.edges.line`.
    let strokeColor: Color?

    public init(
        kind: Relationship.Kind,
        sourceRect: CGRect,
        targetRect: CGRect,
        label: String? = nil,
        sourceLabel: String? = nil,
        targetLabel: String? = nil,
        weight: Int = 1,
        strokeColor: Color? = nil
    ) {
        self.kind = kind
        self.sourceRect = sourceRect
        self.targetRect = targetRect
        self.label = label
        self.sourceLabel = sourceLabel
        self.targetLabel = targetLabel
        self.weight = weight
        self.strokeColor = strokeColor
    }

    private var lineWidthScale: CGFloat {
        min(1 + CGFloat(weight - 1) * 0.35, 3)
    }

    var strokeStyle: StrokeStyle {
        var style = kind.strokeStyle
        style.lineWidth *= lineWidthScale
        return style
    }

    var start: CGPoint { sourceRect.borderPoint(toward: targetRect.center) }
    var end: CGPoint { targetRect.borderPoint(toward: sourceRect.center) }

    var labelPosition: CGPoint {
        CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 8)
    }

    var line: Path {
        Path { path in
            path.move(to: start)
            path.addLine(to: end)
        }
    }
}

// MARK: - Hit Testing

extension RelationshipEdge {
    /// The line widened to at least `lineWidth`, plus the label.
    public func hitPath(lineWidth: CGFloat) -> Path {
        var path = line.strokedPath(StrokeStyle(lineWidth: max(lineWidth, strokeStyle.lineWidth)))
        if let label {
            let halfWidth = CGFloat(label.count) * 3
            // Stroked like the line, so both wind the same way and an overlap isn't a hole.
            path.addPath(Path { label in
                label.move(to: CGPoint(x: labelPosition.x - halfWidth, y: labelPosition.y))
                label.addLine(to: CGPoint(x: labelPosition.x + halfWidth, y: labelPosition.y))
            }.strokedPath(StrokeStyle(lineWidth: 12)))
        }
        return path
    }
}

// MARK: - Connection Points

extension CGRect {
    fileprivate var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }

    /// Where the line from the centre to `other` leaves the rect; the centre itself when it has no direction.
    fileprivate func borderPoint(toward other: CGPoint) -> CGPoint {
        let dx = other.x - midX
        let dy = other.y - midY
        guard abs(dx) > 0.001 || abs(dy) > 0.001 else { return center }
        // The side reached first is where the line leaves.
        let time = min(width / 2 / abs(dx), height / 2 / abs(dy))
        return CGPoint(x: midX + time * dx, y: midY + time * dy)
    }
}
