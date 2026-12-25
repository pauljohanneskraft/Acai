/// `App/AcaiUITests/Support/TapDelivery.swift` decodes the same `rawValue` layout.
struct UITestTouchState: Equatable, Sendable {
    enum Phase: UInt64, Sendable {
        case ready = 1
        case began
        case ended
        case cancelled
    }

    static let notificationName = "de.kraftsoftware.Acai.uitest.touch"

    private(set) var count: UInt64 = 0
    private(set) var phase = Phase.ready

    var rawValue: UInt64 { count << 3 | phase.rawValue }

    mutating func record(_ phase: Phase) {
        if phase == .began { count += 1 }
        self.phase = phase
    }
}

#if os(iOS)
import notify
import UIKit

/// Tells a UI test how the app's last touch ended. Created only under a UI-test fixture.
@MainActor
final class UITestTouchReporter {
    static let app = UITestTouchReporter()

    private(set) var state = UITestTouchState()
    private var token = NOTIFY_TOKEN_INVALID

    init(notificationCenter: NotificationCenter = .default) {
        notify_register_check(UITestTouchState.notificationName, &token)
        publish()
        notificationCenter.addObserver(
            self, selector: #selector(windowBecameVisible), name: UIWindow.didBecomeVisibleNotification, object: nil)
    }

    @objc private func windowBecameVisible(_ notification: Notification) {
        guard let window = notification.object as? UIWindow else { return }
        observe(window)
    }

    private func observe(_ window: UIWindow) {
        guard window.gestureRecognizers?.contains(where: { $0 is UITestTouchRecognizer }) != true else { return }
        window.addGestureRecognizer(UITestTouchRecognizer { [weak self] phase in
            self?.state.record(phase)
            self?.publish()
        })
    }

    private func publish() {
        notify_set_state(token, state.rawValue)
    }
}

/// Can't be prevented, so a scroll view taking a touch from a control doesn't read as a cancelled touch.
final class UITestTouchRecognizer: UIGestureRecognizer {
    private let report: (UITestTouchState.Phase) -> Void

    init(report: @escaping (UITestTouchState.Phase) -> Void) {
        self.report = report
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        report(.began)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        report(.ended)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        report(.cancelled)
        state = .failed
    }
}
#endif
