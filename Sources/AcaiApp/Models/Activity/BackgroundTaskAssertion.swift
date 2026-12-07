import Foundation
#if os(iOS)
import UIKit
#endif

/// Extra time for work the user already started; `onExpiry` runs when the system takes that time back.
@MainActor
protocol BackgroundTaskAsserting: AnyObject {
    func begin(onExpiry: @escaping @Sendable @MainActor () -> Void)
    func end()
}

#if os(iOS)
/// `beginBackgroundTask` extends work already in flight, so it needs no entitlement and no `UIBackgroundModes` key.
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
