import SwiftUI
import Testing
import AcaiRender
@testable import AcaiApp

@Suite("Call graph node style")
struct CallGraphNodeStyleTests {

    /// Every bundled theme, so a hardcoded literal fails here rather than only in a dark-mode golden.
    private static let palettes: [(name: String, palette: DiagramPalette)] = [
        ("light", .light), ("dark", .dark)
    ]

    private func style(_ palette: DiagramPalette, inScope: Bool, isSelected: Bool = false) -> CallGraphNodeStyle {
        CallGraphNodeStyle(palette: palette, isInScope: inScope, isSelected: isSelected)
    }

    @Test("An in-scope node takes its fill, ink and stroke from the palette", arguments: palettes)
    func inScopeMatchesPalette(_ theme: (name: String, palette: DiagramPalette)) {
        let style = style(theme.palette, inScope: true)
        #expect(style.fill == theme.palette.callGraph.inScopeFill, "fill, \(theme.name)")
        #expect(style.ink == theme.palette.canvasInk.primaryInk, "ink, \(theme.name)")
        #expect(style.stroke == theme.palette.neutralStructure.border, "stroke, \(theme.name)")
    }

    @Test("An out-of-scope node takes the out-of-scope fill", arguments: palettes)
    func outOfScopeMatchesPalette(_ theme: (name: String, palette: DiagramPalette)) {
        let style = style(theme.palette, inScope: false)
        #expect(style.fill == theme.palette.callGraph.outOfScopeFill, "fill, \(theme.name)")
        #expect(style.ink == theme.palette.canvasInk.primaryInk, "ink, \(theme.name)")
    }

    @Test("Dark and light resolve to different colours, so the appearance is honoured")
    func darkDiffersFromLight() {
        let light = style(.light, inScope: true)
        let dark = style(.dark, inScope: true)
        #expect(light.fill != dark.fill)
        #expect(light.ink != dark.ink)
        #expect(light.stroke != dark.stroke)
    }

    @Test("Scope is carried by the stroke dash, not by colour alone", arguments: palettes)
    func scopeIsNotColourAlone(_ theme: (name: String, palette: DiagramPalette)) {
        #expect(style(theme.palette, inScope: true).dash.isEmpty, "in scope, \(theme.name)")
        #expect(!style(theme.palette, inScope: false).dash.isEmpty, "out of scope, \(theme.name)")
    }

    @Test("Selection thickens the stroke and tints it with the accent colour", arguments: palettes)
    func selectionOverridesStroke(_ theme: (name: String, palette: DiagramPalette)) {
        let selected = style(theme.palette, inScope: true, isSelected: true)
        #expect(selected.stroke == Color.accentColor, "stroke, \(theme.name)")
        #expect(selected.lineWidth == 2)
        #expect(style(theme.palette, inScope: true).lineWidth == 1)
    }
}
