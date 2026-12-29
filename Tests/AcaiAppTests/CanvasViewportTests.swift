import CoreGraphics
import Testing
import AcaiRender
@testable import AcaiApp

@Suite("Canvas viewport")
struct CanvasViewportTests {
    private func viewport(scale: CGFloat = 1, offset: CGPoint = .zero) -> CanvasViewport {
        CanvasViewport(size: CGSize(width: 1000, height: 800), scale: scale, offset: offset, margin: 100)
    }

    private func box(x: CGFloat, y: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: 50, height: 50)
    }

    @Test("The visible rect undoes the canvas's offset and scale")
    func visibleRectIsInCanvasCoordinates() {
        #expect(viewport(scale: 0.5, offset: CGPoint(x: -100, y: 50)).visibleRect
            == CGRect(x: 200, y: -100, width: 2000, height: 1600))
    }

    @Test("A rect within the margin is realised, one beyond it isn't")
    func marginIsRealised() {
        #expect(viewport().realises(box(x: 1080, y: 100)))
        #expect(!viewport().realises(box(x: 1120, y: 100)))
        #expect(viewport().realises(box(x: -140, y: 100)))
        #expect(!viewport().realises(box(x: -160, y: 100)))
    }

    @Test("The margin is a distance on screen, so zooming out widens it on the canvas")
    func marginFollowsTheScale() {
        #expect(viewport(scale: 0.5).realises(box(x: 2180, y: 100)))
        #expect(!viewport(scale: 0.5).realises(box(x: 2220, y: 100)))
    }

    @Test("A box shrinks with the canvas, so it is off screen sooner to the left and above")
    func boxSizeFollowsTheScale() {
        #expect(!viewport(scale: 0.5).realises(box(x: -260, y: 100)))
        #expect(!viewport(scale: 0.5).realises(box(x: 100, y: -260)))
    }

    @Test("An edge that crosses the viewport is realised although both its ends are off screen")
    func crossingEdgeIsRealised() {
        let crossing = RelationshipEdge(
            kind: .association, sourceRect: box(x: -900, y: 400), targetRect: box(x: 1900, y: 400))
        let outside = RelationshipEdge(
            kind: .association, sourceRect: box(x: -900, y: 2000), targetRect: box(x: 1900, y: 2000))

        #expect(viewport().realises(crossing))
        #expect(!viewport().realises(outside))
    }

    @Test("A canvas without a scale shows nothing")
    func unscaledCanvasShowsNothing() {
        #expect(viewport(scale: 0).visibleRect == .zero)
    }
}
