import AcaiAppModel
import Foundation
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Whether the user is looking at the app right now.
struct AppForeground {
    @MainActor
    var isFrontmost: Bool {
        #if os(macOS)
        NSApplication.shared.isActive
        #else
        UIApplication.shared.applicationState == .active
        #endif
    }
}

/// Posts a finished operation as a local notification, with its address along in `userInfo`.
struct UserNotificationScheduler: OperationNotificationScheduling {
    /// `nonisolated`: conforming to a `@MainActor` protocol isolates the type, and the delegate is not.
    nonisolated static let addressKey = "de.kraftsoftware.Acai.address"

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func post(_ notice: OperationCompletionNotice) async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: notice.title)
        // The codebase's name is the user's own text, never translated.
        content.body = notice.operation.codebaseName
        content.userInfo = [Self.addressKey: notice.address.url.absoluteString]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// Hands an acted-on notification back as an `acai://` link; `@unchecked Sendable` as it has no state.
final class OperationNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor static let standard = OperationNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let stored = response.notification.request.content.userInfo[UserNotificationScheduler.addressKey]
        if let stored = stored as? String, let url = URL(string: stored), AppAddress(url: url) != nil {
            Task { @MainActor in
                #if os(macOS)
                _ = NSWorkspace.shared.open(url)
                #else
                UIApplication.shared.open(url)
                #endif
            }
        }
        completionHandler()
    }
}

extension ActivityCenter {
    /// Only the shipping app calls this: a test process has no notification centre to reach.
    func announceFinishedOperations(namingCodebasesFrom store: ProjectStore) {
        UNUserNotificationCenter.current().delegate = OperationNotificationDelegate.standard
        codebaseName = { @MainActor [weak store] codebaseID in
            store?.projects.flatMap(\.codebases).first { $0.id == codebaseID }?.name
        }
        notifier = OperationNotifier(
            scheduler: UserNotificationScheduler(),
            isFrontmost: { AppForeground().isFrontmost })
    }
}
