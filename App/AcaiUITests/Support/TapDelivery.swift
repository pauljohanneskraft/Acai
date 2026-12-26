import XCTest
#if os(iOS)
import notify
#endif

/// Repeats a tap only when the app reports the system cancelled its touch, so the tap acts at most once.
@MainActor
struct TapDelivery {
    let target: XCUIElement

    func perform(
        _ description: String, attempts: Int = 3,
        file: StaticString = #filePath, line: UInt = #line, _ tap: @MainActor () -> Void
    ) {
        #if os(iOS)
        for attempt in 1...attempts {
            guard let before = AppTouch.latest else {
                XCTFail("the app reports no touches, so a cancelled one can't be told apart", file: file, line: line)
                return
            }
            tap()
            guard before.nextOutcome() == .cancelled else { return }
            // A toolbar menu opens on touch-down and then covers its button, so a cancelled touch can still have acted.
            guard target.exists, target.isHittable else { return }
            XCTContext.runActivity(named: "The simulator cancelled touch \(attempt) on \(description)") { _ in }
        }
        XCTFail("the simulator cancelled all \(attempts) touches on \(description)", file: file, line: line)
        #else
        tap()
        #endif
    }
}

#if os(iOS)
/// Decodes the layout of the app's `UITestTouchState`.
private struct AppTouch: Equatable {
    enum Phase: UInt64 {
        case ready = 1
        case began
        case ended
        case cancelled
    }

    let count: UInt64
    let phase: Phase

    /// Read from a Darwin notification's state, which costs no accessibility query.
    static var latest: AppTouch? {
        var token = NOTIFY_TOKEN_INVALID
        var state: UInt64 = 0
        notify_register_check("de.kraftsoftware.Acai.uitest.touch", &token)
        notify_get_state(token, &state)
        notify_cancel(token)
        return Phase(rawValue: state & 0b111).map { AppTouch(count: state >> 3, phase: $0) }
    }

    /// `nil` when no later touch ended or was cancelled in time.
    func nextOutcome(within timeout: TimeInterval = 1) -> Phase? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let latest = AppTouch.latest, latest.count != count, latest.phase != .began { return latest.phase }
            Thread.sleep(forTimeInterval: 0.02)
        } while Date() < deadline
        return nil
    }
}
#endif
