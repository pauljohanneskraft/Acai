# Review instructions

`CLAUDE.md` at the repository root is the source of truth for this codebase's conventions; review
against it.

For any change that adds or changes a test, other than a journey or screenshot golden, check rule 3 of
its "Before a change is done" section, run at least one break the PR doesn't list, and flag:

- a new or changed test missing from the PR's break → failing test list, with no reason given
- a listed break that doesn't make the named test fail on its own expectation
- a test that still passes under a break it should catch

For any change under `App/AcaiUITests/`, or any app change a journey drives, check the rules in its
"Writing a UI journey" section and flag:

- a tap outside `tapWhenReady` / `tap(_:until:)` / `tapDelivered`, or `tap(_:until:)` on an action with a side effect
- a side-effecting tap repeated for any reason other than the cancelled touch `TapDelivery` handles
- a wait outside `waitOrFail` / `waitForDisappearanceOrFail` / `AsyncOperation.waitUntilLoaded`, a
  `Thread.sleep` in a journey, or a timeout other than `.uiTransition` / `.uiWork`
- a raised timeout, a widened screenshot threshold, or a retry added to make a journey pass
- a new async operation without `.loading`/`.loaded`/`.error` identifiers, or a new interactive
  element without an accessibility identifier
- a screenshot state that could capture per-run content (paths, dates, IDs)
- navigation or fixture setup copied between journeys instead of reusing a screen action or
  `Support/SeededFixture.swift`
- selecting a just-created item directly instead of through `ProjectBrowserViewModel.open(_:)`
- a journey waiting on a signal inside a transient presentation (menu, popover, sheet), or view state
  that must survive an identity reset kept below that reset
- a capture outside `validateScreenshot` that doesn't clear `SystemBanners` first, or a `SystemBanners` check
  before a tap
- polling several accessibility properties in a loop instead of one query that encodes the condition
