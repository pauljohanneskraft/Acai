import SwiftUI
import AcaiDiagram
import AcaiRender

/// The palette-resolved colours and stroke of one call-graph node.
struct CallGraphNodeStyle {
    let palette: DiagramPalette
    let isInScope: Bool
    let isSelected: Bool

    var fill: Color {
        isInScope ? palette.callGraph.inScopeFill : palette.callGraph.outOfScopeFill
    }

    var ink: Color { palette.canvasInk.primaryInk }

    var stroke: Color {
        isSelected ? Color.accentColor : palette.neutralStructure.border
    }

    var lineWidth: CGFloat { isSelected ? 2 : 1 }

    /// Out-of-scope stays legible without colour, as it does in `CallGraphSnapshotView`.
    var dash: [CGFloat] { isInScope ? [] : [4, 3] }

    var strokeStyle: StrokeStyle { StrokeStyle(lineWidth: lineWidth, dash: dash) }
}

/// A rounded monospaced box for one call-graph method, themed from the diagram palette.
struct CallGraphNodeView: View {
    let node: CallGraph.Node
    let isSelected: Bool

    @Environment(\.diagramPalette) private var palette

    private var style: CallGraphNodeStyle {
        CallGraphNodeStyle(palette: palette, isInScope: node.inScope, isSelected: isSelected)
    }

    var body: some View {
        Text(verbatim: node.label)
            .font(.system(.caption, design: .monospaced))
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, .spacingS)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(style.ink)
            .background(RoundedRectangle(cornerRadius: 8).fill(style.fill))
            .overlay(
                RoundedRectangle(cornerRadius: 8).strokeBorder(style.stroke, style: style.strokeStyle)
            )
            .accessibilityIdentifier("diagram.callGraphNode.\(node.id)")
    }
}
