#if os(macOS)
import XCTest

/// A diagram opens in a window of its own, and is never shown by two windows at once.
@MainActor
final class NewWindowJourneyTests: UIJourneyTestCase {
    func testADiagramInItsOwnWindowIsBroughtForwardRatherThanShownTwice() {
        let detail = openSeededProject()

        detail.openFreeformDiagramInNewWindow(id: seeded.freeformDiagramID)
        XCTAssertEqual(app.windows.count, 2, "Open in New Window must add a window, not replace the first.")

        // The new window opens in front, covering the first one.
        ProjectBrowserScreen(app: app).cycleWindows()
        let showWindow = app.buttons["diagramOpenElsewhere.showWindowButton"]
        detail.freeformDiagramRow(id: seeded.freeformDiagramID)
            .tap("the freeform diagram's row in the first window", until: showWindow)

        showWindow.tapWhenReady("Show Window")
        app.windows.firstMatch.descendants(matching: .any)["diagram.checkpointsButton"]
            .waitOrFail("the diagram's own window, brought to the front")
        XCTAssertEqual(app.windows.count, 2, "Show Window must focus the existing window, not open another.")
    }
}
#endif
