import XCTest
#if os(macOS)
import AppKit
#endif

@MainActor
final class ProjectBrowserScreen {
    let app: XCUIApplication

    init(app: XCUIApplication) {
        self.app = app
    }

    /// Not a `.buttons` query — the button's `.buttonStyle(.plain)` strips native AppKit button
    /// chrome on macOS, so it no longer exposes as `AXButton`/`XCUIElementType.button` there.
    var newProjectButton: XCUIElement { app.descendants(matching: .any)["sidebar.newProjectButton"] }

    var emptyState: XCUIElement { app.descendants(matching: .any)["sidebar.emptyState"] }
    var emptyStateNewProjectButton: XCUIElement {
        app.descendants(matching: .any)["sidebar.emptyState.newProjectButton"]
    }
    var deleteProjectConfirmButton: XCUIElement { app.buttons["sidebar.project.delete.confirmButton"] }
    var deleteCodebaseConfirmButton: XCUIElement {
        app.buttons.matching(identifier: "sidebar.codebase.delete.confirmButton").firstMatch
    }

    /// Not necessarily a `.buttons` query — SwiftUI's `List(selection:)` row/`DisclosureGroup` label
    /// surfaces to the accessibility tree in a shape that varies by platform.
    func projectRow(id: String) -> XCUIElement {
        app.descendants(matching: .any)["sidebar.project.\(id)"]
    }

    /// The row's label, not a subscript: the identifier also reaches the never-hittable icon.
    func codebaseRow(id: String) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "identifier == %@", "sidebar.codebase.\(id)")
        ).firstMatch
    }

    /// A predicate rather than a subscript: identifier subscripts are capped at 128 characters, which a
    /// fixture's `file://` remote URL exceeds. The row's icon carries the identifier too, and an icon
    /// never reports as hittable, so this matches the row's label — what a codebase row is tapped by.
    func repositoryRow(remoteURL: String) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "identifier == %@", "sidebar.repository.\(remoteURL)")
        ).firstMatch
    }

    /// Scoped to the sidebar's own rows — a detail screen may list a codebase under the same name.
    func sidebarCodebaseRow(named name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'sidebar.codebase.' AND (label == %@ OR value == %@ OR title == %@)",
            name, name, name
        )).firstMatch
    }

    /// Only exists on compact width, where a pushed detail screen covers the sidebar.
    var backButton: XCUIElement { app.buttons["BackButton"] }

    /// The field a row being renamed turns into. Not per-row: only one row renames at a time, and a
    /// codebase added during the journey has an id the journey can't predict.
    var codebaseRenameField: XCUIElement { app.textFields["sidebar.codebase.renameField"] }

    /// Renames a codebase through its own sidebar row, committing with Return, then waits for the row
    /// under its new name.
    func renameCodebase(
        from name: String, to newName: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        RowRenameAffordance(app: app).tapRename(
            on: sidebarCodebaseRow(named: name), "the codebase's sidebar row", file: file, line: line)
        codebaseRenameField.clearAndTypeText(newName + "\n", file: file, line: line)
        codebaseRenameField.waitForDisappearanceOrFail("the rename field", file: file, line: line)
        sidebarCodebaseRow(named: newName).waitOrFail(
            "the renamed codebase's sidebar row", file: file, line: line)
    }

    /// Deletes through the row's own affordance, then confirms.
    func deleteCodebase(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        RowDeleteAffordance(app: app).tapDelete(on: row, "the codebase's sidebar row", file: file, line: line)
        deleteCodebaseConfirmButton.tapWhenReady("the codebase delete confirmation", file: file, line: line)
        row.waitForDisappearanceOrFail("the deleted codebase's sidebar row", file: file, line: line)
    }

    /// The row's label, not a subscript: the identifier also reaches the never-hittable icon.
    func freeformDiagramRow(id: String) -> XCUIElement {
        app.staticTexts.matching(identifier: "sidebar.freeformDiagram.\(id)").firstMatch
    }

    /// Duplicates through the row's context menu, then waits for the copy, which opens by itself.
    func duplicateFreeformDiagram(id: String, file: StaticString = #filePath, line: UInt = #line) {
        // By identifier: iOS gives the canvas's Place button the same label, "Duplicate".
        let duplicate = app.descendants(matching: .any)
            .matching(identifier: "sidebar.freeformDiagram.\(id).duplicate").firstMatch
        freeformDiagramRow(id: id).reveal(
            "the freeform diagram's sidebar row", until: duplicate, recoveringThrough: backButton,
            file: file, line: line
        ) { row in
            #if os(macOS)
            row.rightClick()
            #else
            row.press(forDuration: 1.5)
            #endif
        }
        duplicate.tapWhenReady("the row's Duplicate action", file: file, line: line)
        FreeformDiagramScreen(app: app).openedIndicator
            .waitOrFail("the duplicated diagram", file: file, line: line)
    }

    #if os(macOS)
    /// Selects the row (until `selected` shows), presses ⌫, then confirms.
    func deleteCodebaseWithKeyboard(
        _ row: XCUIElement, until selected: XCUIElement,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        row.tap("the codebase's sidebar row", until: selected, file: file, line: line)
        app.typeShortcut(
            "⌫", key: XCUIKeyboardKey.delete.rawValue, modifierFlags: [],
            until: deleteCodebaseConfirmButton, file: file, line: line)
        deleteCodebaseConfirmButton.tapWhenReady("the codebase delete confirmation", file: file, line: line)
        row.waitForDisappearanceOrFail("the deleted codebase's sidebar row", file: file, line: line)
    }
    #endif

    /// For a codebase added at test runtime (e.g. cloned from GitHub), whose `id` is a fresh random
    /// UUID the test can't predict ahead of time — matches the row's visible name label instead.
    func codebaseRow(named name: String) -> XCUIElement {
        app.staticTexts[name].firstMatch
    }

    // MARK: - Quick Open

    var quickOpenButton: XCUIElement { app.buttons["sidebar.quickOpenButton"] }

    /// ⇧⌘O, from the Mac's menu bar or an iPad's hardware keyboard. A key event goes to whatever is
    /// frontmost, so a system banner swallows it the way it swallows a tap — the tap helpers clear one
    /// first, and typing must too.
    func openQuickOpenWithKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        newProjectButton.waitOrFail("the project browser", file: file, line: line)
        app.typeShortcut(
            "⇧⌘O", key: "o", modifierFlags: [.command, .shift], until: QuickOpenScreen(app: app).searchField,
            file: file, line: line)
    }

    /// Opens Quick Open through whichever entry point this platform and width actually has.
    func openQuickOpen(file: StaticString = #filePath, line: UInt = #line) {
        #if os(macOS)
        // macOS's only entry point is ⇧⌘O (`QuickOpenCommands`) — there is no toolbar button there.
        openQuickOpenWithKeyboard(file: file, line: line)
        #else
        quickOpenButton.tap(
            "the Quick Open entry point", until: QuickOpenScreen(app: app).searchField, file: file, line: line)
        #endif
    }

    /// ⌘/, from the Mac's menu bar or an iPad's hardware keyboard.
    func openKeyboardShortcutsWithKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        newProjectButton.waitOrFail("the project browser", file: file, line: line)
        #if os(macOS)
        // Each press opens another panel window on macOS, so it is never repeated there.
        let attempts = 1
        #else
        let attempts = 3
        #endif
        app.typeShortcut(
            "⌘/", key: "/", modifierFlags: .command, until: KeyboardShortcutsScreen(app: app).panel,
            attempts: attempts, file: file, line: line)
    }

    // MARK: - Links

    /// Opens an `acai://` address the way another app would. The app must already be showing a screen:
    /// the caller waits for one first. On iOS, `relaunching` delivers it to a fresh launch instead of
    /// the running app, whose layout the system's delivery shifts down by a status bar's height.
    func openLink(
        _ address: String, relaunching: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) {
        guard let url = URL(string: address) else {
            XCTFail("Not a URL: \(address)", file: file, line: line)
            return
        }
        #if os(macOS)
        // `XCUIApplication.open(_:)` launches another instance on macOS, whose window then covers this
        // one. Launch Services hands the link to the running instance, as it does for a real link.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "de.kraftsoftware.Acai")
            .max { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        guard let bundleURL = running?.bundleURL else {
            XCTFail("The app under test isn't running", file: file, line: line)
            return
        }
        let delivered = XCTestExpectation(description: "Launch Services delivers \(address)")
        nonisolated(unsafe) var failure: Error?
        NSWorkspace.shared.open([url], withApplicationAt: bundleURL, configuration: .init()) { _, error in
            failure = error
            delivered.fulfill()
        }
        guard XCTWaiter().wait(for: [delivered], timeout: .uiTransition) == .completed, failure == nil else {
            XCTFail("Couldn't open \(address): \(failure?.localizedDescription ?? "timed out")", file: file, line: line)
            return
        }
        app.activate()
        #else
        if relaunching {
            app.open(url)
        } else {
            XCUIDevice.shared.system.open(url)
        }
        #endif
    }

    #if os(macOS)
    /// Window › Cycle Through Windows (⌘`), as a user brings a covered window forward.
    func cycleWindows() {
        app.typeKey("`", modifierFlags: .command)
    }
    #endif

    // MARK: - Settings

    var settingsButton: XCUIElement { app.buttons["sidebar.settingsButton"] }

    /// macOS reaches Settings via the real `Settings` scene (⌘,); iOS via the sidebar's gear button.
    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        let patField = GitHubAccountScreen(app: app).patField
        #if os(macOS)
        newProjectButton.waitOrFail("the project browser", file: file, line: line)
        app.typeKey(",", modifierFlags: .command)
        SettingsScreen(app: app).accountsPane.waitOrFail("the Settings window", file: file, line: line)
        #else
        settingsButton.tap("Settings", until: SettingsScreen(app: app).sheet, file: file, line: line)
        #endif
        patField.waitOrFail("the Settings accounts section", file: file, line: line)
    }

    func closeSettings(file: StaticString = #filePath, line: UInt = #line) {
        let settings = SettingsScreen(app: app)
        #if os(macOS)
        app.typeKey("w", modifierFlags: .command)
        settings.accountsPane.waitForDisappearanceOrFail("the Settings window", file: file, line: line)
        #else
        settings.doneButton.tapWhenReady("the Settings sheet's Done button", file: file, line: line)
        settings.sheet.waitForDisappearanceOrFail("the Settings sheet", file: file, line: line)
        #endif
    }

    // MARK: - Activity indicator

    var activityIndicatorButton: XCUIElement { app.descendants(matching: .any)["activity.indicatorButton"] }
    func activityRow(id: String) -> XCUIElement { app.descendants(matching: .any)["activity.row.\(id)"] }
    func activityCancelButton(id: String) -> XCUIElement { app.buttons["activity.cancelButton.\(id)"] }
    var activityEmptyState: XCUIElement { app.descendants(matching: .any)["activity.emptyState"] }
    var activityDoneButton: XCUIElement { app.buttons["activity.doneButton"] }
}
