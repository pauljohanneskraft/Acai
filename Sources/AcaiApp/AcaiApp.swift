import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The app's shared root scene content. `AcaiApp` is a library, not an executable — each platform's
/// real `@main` entry point lives in the XcodeGen-generated Xcode project under `App/` (one file
/// per platform, owning that platform's Info.plist/entitlements/asset catalog) and just wraps this
/// scene. Only one type in the final linked binary may carry `@main`, so it can't live here.
public struct AcaiRootScene: Scene {
    // Shared across scenes (the main `WindowGroup` and macOS's `Settings` scene, which is a
    // *separate* `Scene` a view-owned `@StateObject` on `ProjectBrowserView` can't reach) — see
    // each type's own doc comment for why it has to live here rather than lower in the hierarchy.
    @StateObject private var projectStore = ProjectStore.app
    @StateObject private var accountStore = GitHubAccountStore()
    @StateObject private var settingsPresenter = SettingsPresenter()
    @StateObject private var keyboardShortcutsPresenter = KeyboardShortcutsPresenter()
    @StateObject private var browserWindows = BrowserWindows()
    #if !os(macOS)
    // The one scene's Quick Open — see `QuickOpenPresenter` for why macOS's is per window instead.
    @StateObject private var quickOpenPresenter = QuickOpenPresenter()
    #endif
    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    #endif

    public init() {
        // A journey keeps the app frontmost, and a permission prompt would interrupt it.
        if UITestFixtureResolver().resolveBaseDir() == nil {
            ProjectStore.app.activityCenter.announceFinishedOperations(namingCodebasesFrom: .app)
        }
        #if os(iOS)
        // A text cursor blinks, so any capture of a focused field alternates forever and never
        // settles — the caret is per-run content in the same way a clock is. Hidden for a UI-test
        // launch only; `resolveBaseDir()` is inert in release.
        if UITestFixtureResolver().resolveBaseDir() != nil {
            UITextField.appearance().tintColor = .clear
            // The simulator can deliver one animation's start twice, so XCTest's idle check never settles.
            UIView.setAnimationsEnabled(false)
            _ = UITestTouchReporter.app
        }
        #elseif os(macOS)
        // No queue: the block has to finish before the notification returns and the process exits.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                ProjectStore.app.saveUnsavedProjects()
                ProjectStore.app.saveWaitingDiagrams()
            }
        }
        #endif
    }

    public var body: some Scene {
        WindowGroup {
            ProjectBrowserView(store: projectStore)
                .modifier(DiagramThemeProvider())
                // Links open in an existing main window rather than a new one each.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .preferredColorScheme(UITestFixtureResolver().resolveColorScheme())
                .forcingDynamicTypeSize(UITestFixtureResolver().resolveDynamicTypeSize())
                #if os(iOS)
                // The clock, date and battery would otherwise differ in every UI-test screenshot.
                .statusBarHidden(UITestFixtureResolver().resolveBaseDir() != nil)
                // Only iOS suspends a backgrounded app, so only iOS asks for time to finish started work.
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background:
                        projectStore.saveUnsavedProjects()
                        projectStore.saveWaitingDiagrams()
                        projectStore.activityCenter.continueInBackground()
                    case .active:
                        projectStore.activityCenter.stopContinuingInBackground()
                    default:
                        break
                    }
                }
                #endif
        }
        // A shortcut bound only in a macOS-only command is silently missing from an iPad's hardware
        // keyboard. `KeyboardShortcutReferenceTests` rejects that unless the shortcut's group is
        // `isMacOSOnly`, which is why only the commands below are attached on macOS alone.
        .commands {
            ProjectCommands()
            DiagramThemeCommands()
            KeyboardShortcutCommands()
            QuickOpenCommands()
            #if os(macOS)
            BrowserWindowCommands()
            SidebarDeleteCommands()
            #endif
        }
        // Scene-level (not just on the `WindowGroup`'s content view) so `.commands` above — which
        // renders into the menu bar, a separate view hierarchy from the window's content — can also
        // read these via `@EnvironmentObject` (`KeyboardShortcutCommands` and, off macOS,
        // `QuickOpenCommands` need theirs).
        .environmentObject(accountStore)
        .environmentObject(projectStore)
        .environmentObject(settingsPresenter)
        .environmentObject(keyboardShortcutsPresenter)
        .environmentObject(browserWindows)
        #if !os(macOS)
        .environmentObject(quickOpenPresenter)
        #endif
        #if os(macOS)
        WindowGroup(id: BrowserWindowCommands.windowID, for: AppAddress.self) { $address in
            ProjectBrowserView(store: projectStore, windowAddress: $address)
                .modifier(DiagramThemeProvider())
                .preferredColorScheme(UITestFixtureResolver().resolveColorScheme())
                .forcingDynamicTypeSize(UITestFixtureResolver().resolveDynamicTypeSize())
        }
        // Links go to a main window, never spawn one of these.
        .handlesExternalEvents(matching: [])
        .environmentObject(accountStore)
        .environmentObject(projectStore)
        .environmentObject(settingsPresenter)
        .environmentObject(keyboardShortcutsPresenter)
        .environmentObject(browserWindows)
        WindowGroup(id: KeyboardShortcutCommands.windowID) {
            KeyboardShortcutsPanel()
        }
        // The real `Settings` scene (⌘,) — `accountStore` is the same instance the main window's
        // `NewCodebaseSheet` reads, so signing in/out here is reflected there immediately.
        Settings {
            SettingsView()
                .environmentObject(projectStore)
                .environmentObject(accountStore)
        }
        #endif
    }
}
