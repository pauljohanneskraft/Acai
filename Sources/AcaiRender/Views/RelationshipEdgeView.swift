import SwiftUI

/// One edge as its own view, for the image exports.
public struct RelationshipEdgeView: View {
    let edge: RelationshipEdge

    @Environment(\.diagramPalette) private var palette

    public init(_ edge: RelationshipEdge) {
        self.edge = edge
    }

    public var body: some View {
        let drawing = RelationshipEdgeDrawing(edge, palette: palette)
        ZStack {
            ForEach(drawing.marks.indices, id: \.self) { index in
                let mark = drawing.marks[index]
                if let stroke = mark.stroke {
                    mark.path.stroke(mark.color, style: stroke)
                } else {
                    mark.path.fill(mark.color)
                }
            }
            ForEach(drawing.captions.indices, id: \.self) { index in
                drawing.text(drawing.captions[index]).position(drawing.captions[index].position)
            }
        }
    }
}

/// Every edge of a live canvas in one drawing, sized to the viewport so its backing store stays small.
public struct RelationshipEdgeCanvas: View {
    let edges: [RelationshipEdge]
    let scale: CGFloat
    let offset: CGPoint

    @Environment(\.diagramPalette) private var palette

    public init(edges: [RelationshipEdge], scale: CGFloat, offset: CGPoint) {
        self.edges = edges
        self.scale = scale
        self.offset = offset
    }

    public var body: some View {
        Canvas { context, _ in
            context.translateBy(x: offset.x, y: offset.y)
            context.scaleBy(x: scale, y: scale)
            for edge in edges {
                RelationshipEdgeDrawing(edge, palette: palette).draw(in: context)
            }
        }
    }
}
