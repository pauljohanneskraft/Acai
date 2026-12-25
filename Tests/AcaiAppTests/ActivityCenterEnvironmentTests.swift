#if os(macOS)
import AcaiCore
import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AcaiApp

/// A missing injection traps when the reading view's body runs, so a regression crashes the test process.
@Suite("ActivityCenter environment", .timeLimit(.minutes(1)))
@MainActor
struct ActivityCenterEnvironmentTests {
    @Test("A browser window's screens find the ActivityCenter", arguments: Screen.allCases)
    func browserWindowInjectsTheActivityCenter(screen: Screen) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-environment-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(
            baseDir: root, analysisStore: AnalysisStore(directory: root.appendingPathComponent("analysis-store")))
        let remote = try #require(URL(string: "https://example.com/widgets.git"))
        let codebase = Codebase(
            name: "Widgets", directoryPath: root.path,
            repository: CodebaseRepositoryReference(remoteURL: remote, ref: "main"))
        let project = Project(title: "Demo", subtitle: "", codebases: [codebase])
        store.projects = [project]
        let address: AppAddress = switch screen {
        case .project:
            .project(project.id)
        case .codebase:
            .codebase(codebase.id)
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = NSHostingController(
            rootView: ProjectBrowserView(store: store, windowAddress: .constant(address))
                .environmentObject(GitHubAccountStore(
                    tokenStore: GitHubTokenStore(fileURL: root.appendingPathComponent("github-token.json"))))
                .environmentObject(store)
                .environmentObject(SettingsPresenter())
                .environmentObject(KeyboardShortcutsPresenter())
                .environmentObject(BrowserWindows()))
        window.layoutIfNeeded()
        // The sidebar's `List` only builds its rows once the window resizes.
        window.setContentSize(NSSize(width: 1200, height: 800))
        window.layoutIfNeeded()
    }

    enum Screen: CaseIterable { case project, codebase }
}
#endif
