import Testing
@testable import AcaiApp
#if os(iOS)
import notify
import UIKit
#endif

@Suite("UI-test touch reporting")
struct UITestTouchReporterTests {
    @Test func onlyATouchDownCountsAsANewTouch() {
        var state = UITestTouchState()
        #expect(state.rawValue == 1)

        state.record(.began)
        #expect(state.rawValue == 1 << 3 | 2)
        state.record(.ended)
        #expect(state.rawValue == 1 << 3 | 3)

        state.record(.began)
        state.record(.cancelled)
        #expect(state.rawValue == 2 << 3 | 4)
    }

    #if os(iOS)
    @MainActor
    @Test func aCancelledTouchIsPublishedAsCancelledAndALiftedOneAsEnded() throws {
        let center = NotificationCenter()
        let reporter = UITestTouchReporter(notificationCenter: center)
        let window = UIWindow()
        center.post(name: UIWindow.didBecomeVisibleNotification, object: window)
        let recognizer = try #require(window.gestureRecognizers?.compactMap { $0 as? UITestTouchRecognizer }.first)

        recognizer.touchesBegan([UITouch()], with: UIEvent())
        recognizer.touchesCancelled([UITouch()], with: UIEvent())
        #expect(reporter.state.phase == .cancelled)
        #expect(publishedState == reporter.state.rawValue)

        recognizer.touchesBegan([UITouch()], with: UIEvent())
        recognizer.touchesEnded([UITouch()], with: UIEvent())
        #expect(reporter.state.phase == .ended)
        #expect(reporter.state.count == 2)
        #expect(publishedState == reporter.state.rawValue)
    }

    @MainActor
    @Test func aWindowShownTwiceReportsEachTouchOnce() {
        let center = NotificationCenter()
        let window = UIWindow()
        withExtendedLifetime(UITestTouchReporter(notificationCenter: center)) {
            center.post(name: UIWindow.didBecomeVisibleNotification, object: window)
            center.post(name: UIWindow.didBecomeVisibleNotification, object: window)
        }
        #expect(window.gestureRecognizers?.count { $0 is UITestTouchRecognizer } == 1)
    }

    @MainActor
    @Test func theRecognizerNeitherTakesTouchesNorLosesThemToAnotherGesture() {
        let recognizer = UITestTouchRecognizer { _ in }
        let pan = UIPanGestureRecognizer()
        #expect(!recognizer.canPrevent(pan))
        #expect(!recognizer.canBePrevented(by: pan))
        #expect(!recognizer.cancelsTouchesInView)
        #expect(!recognizer.delaysTouchesEnded)
    }

    private var publishedState: UInt64 {
        var token = NOTIFY_TOKEN_INVALID
        var state: UInt64 = 0
        notify_register_check(UITestTouchState.notificationName, &token)
        notify_get_state(token, &state)
        notify_cancel(token)
        return state
    }
    #endif
}
