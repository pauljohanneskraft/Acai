import SwiftUI
import AcaiCore

/// What one edge puts on screen, in drawing order.
struct RelationshipEdgeDrawing {
    struct Mark {
        let path: Path
        let color: Color
        /// `nil` fills the path.
        var stroke: StrokeStyle?
    }

    struct Caption {
        let text: String
        let fontSize: CGFloat
        let position: CGPoint
    }

    let marks: [Mark]
    let captions: [Caption]
    private let ink: Color

    init(_ edge: RelationshipEdge, palette: DiagramPalette) {
        let (start, end) = (edge.start, edge.end)
        let angle = atan2(end.y - start.y, end.x - start.x)
        let color = edge.strokeColor ?? palette.edges.line
        let outline = StrokeStyle(lineWidth: edge.strokeStyle.lineWidth)
        var marks = [Mark(path: edge.line, color: color, stroke: edge.strokeStyle)]

        switch edge.kind {
        case .inheritance, .conformance, .extension:
            let triangle = UMLArrowHead(point: end, angle: angle, size: 12).emptyTriangle
            marks.append(Mark(path: triangle, color: palette.edges.decorationFill))
            marks.append(Mark(path: triangle, color: color, stroke: outline))
        case .association, .dependency, .nesting:
            let arrow = UMLArrowHead(point: end, angle: angle, size: 10).openArrow
            marks.append(Mark(path: arrow, color: color, stroke: outline))
        case .composition, .aggregation:
            let diamond = UMLArrowHead(point: start, angle: angle - .pi, size: 10).filledDiamond
            let fill = edge.kind.isSourceDecorationFilled ? color : palette.edges.decorationFill
            marks.append(Mark(path: diamond, color: fill))
            marks.append(Mark(path: diamond, color: color, stroke: outline))
        }

        self.marks = marks
        self.ink = palette.edges.labelInk
        self.captions = [
            edge.label.map {
                Caption(text: $0, fontSize: 10, position: edge.labelPosition)
            },
            edge.sourceLabel.map {
                Caption(text: $0, fontSize: 9, position: start.multiplicityPosition(toward: end))
            },
            edge.targetLabel.map {
                Caption(text: $0, fontSize: 9, position: end.multiplicityPosition(toward: start))
            }
        ].compactMap(\.self)
    }

    /// Explicit ink, so a label stays readable in dark mode against the light canvas.
    func text(_ caption: Caption) -> Text {
        Text(verbatim: caption.text)
            .font(.system(size: caption.fontSize, design: .monospaced))
            .foregroundColor(ink)
    }

    func draw(in context: GraphicsContext) {
        for mark in marks {
            if let stroke = mark.stroke {
                context.stroke(mark.path, with: .color(mark.color), style: stroke)
            } else {
                context.fill(mark.path, with: .color(mark.color))
            }
        }
        for caption in captions {
            context.draw(text(caption), at: caption.position)
        }
    }
}

extension CGPoint {
    /// Nudged to one side so it doesn't sit under the node or the arrow head.
    fileprivate func multiplicityPosition(toward other: CGPoint) -> CGPoint {
        let dx = other.x - x
        let dy = other.y - y
        let length = max(0.001, (dx * dx + dy * dy).squareRoot())
        let (ux, uy) = (dx / length, dy / length)
        return CGPoint(x: x + ux * 16 - uy * 9, y: y + uy * 16 + ux * 9)
    }
}
