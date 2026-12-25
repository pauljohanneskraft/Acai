import XCTest

/// Matching, stepping and the unmatched query are `ClassDiagramViewModelTests` and `DiagramSearchSummaryTests`.
@MainActor
final class ClassDiagramSearchJourneyTests: UIJourneyTestCase {
    /// Checks the field too: "Bas" has the same match count as "Base".
    private func search(
        _ diagram: ClassDiagramScreen, for text: String, expecting expected: String,
        attempts: Int = 3, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<attempts {
            diagram.searchField.clearAndTypeText(text, file: file, line: line)
            if diagram.searchField(holding: text).appears(within: .uiTransition / 2),
               diagram.searchMatchSummary(reading: expected).appears(within: .uiTransition / 2) { return }
        }
        XCTFail("searching for '\(text)' never reported '\(expected)'", file: file, line: line)
    }

    private func assertTypeNodesDrawn(
        _ diagram: ClassDiagramScreen, _ names: [String], _ expectation: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let missing = names.filter { !diagram.typeNode(named: $0).exists }
        XCTAssertTrue(
            missing.isEmpty, "\(missing.joined(separator: ", ")) should \(expectation)", file: file, line: line
        )
    }

    func testFindNodeByNameNarrowsAndDismissRestoresTheDiagram() throws {
        let codebaseDetail = openPreindexedSeededCodebase()
        let diagram = codebaseDetail.createDiagram(type: "class", as: ClassDiagramScreen.self)

        // One wait for both "Base is drawn" and "Base reaches VoiceOver".
        diagram.describedTypeNode(named: "Base")
            .waitOrFail("the Base type node, described to VoiceOver", timeout: .uiWork)
        assertTypeNodesDrawn(diagram, ["Derived", "Helper", "Worker"], "be drawn alongside Base")
        diagram.relationship(from: "Derived", to: "Base", describing: "Inheritance")
            .waitOrFail("the Derived → Base relationship, described to VoiceOver as inheritance")
        // See `SeededProjectWalkthroughJourneyTests`: the initial centring races the status bar hiding.
        diagram.tapFitToView()

        diagram.openSearch()

        search(diagram, for: "Base", expecting: "1 match")
        validateScreenshot("ClassDiagram", state: "searching")

        diagram.searchNextButton.waitUntilEnabled("the search's Next Match button, once a query matches")

        diagram.searchDismissButton.tapWhenReady("the search's Dismiss button")
        diagram.searchField.waitForDisappearanceOrFail("the search field after dismissing search")
        // Dismissing search touches only the search UI's own state.
        assertTypeNodesDrawn(diagram, ["Base", "Derived", "Helper", "Worker"], "survive dismissing search")
    }
}
