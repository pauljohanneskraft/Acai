import Foundation
#if os(iOS)
import UIKit
#endif

/// Extra time for work the user already started, so leaving the app does not throw it away.
/// `onExpiry` runs when the system is about to take that time back.
@MainActor
protocol BackgroundTaskAsserting: AnyObject {
    func begin(onExpiry: @escaping @Sendable @MainActor () -> Void)
    func end()
}

#if os(iOS)
/// `beginBackgroundTask` only extends an operation already in flight, so it needs neither an
/// entitlement nor a `UIBackgroundModes` key — unlike the scheduled-refresh APIs this app does not use.
@MainActor
final class UIKitBackgroundTaskAssertion: BackgroundTaskAsserting {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    func begin(onExpiry: @escaping @Sendable @MainActor () -> Void) {
        guard identifier == .invalid else { return }
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Activity continuation") { [weak self] in
            MainActor.assumeIsolated {
                onExpiry()
                self?.end()
            }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
#endif
