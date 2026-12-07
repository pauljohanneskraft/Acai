import AcaiTestSupport
import Foundation
import Testing
@testable import AcaiApp

/// Drives the `BackgroundTaskAsserting` seam directly: no unit test gets a real expiration from the system.
@Suite("Background continuation", .timeLimit(.minutes(1)))
@MainActor
struct ActivityCenterBackgroundContinuationTests {
    @MainActor
    private final class AssertionSpy: BackgroundTaskAsserting {
        private(set) var beginCount = 0
        private(set) var endCount = 0
        private var onExpiry: (@Sendable @MainActor () -> Void)?

        var isHeld: Bool { onExpiry != nil }

        func begin(onExpiry: @escaping @Sendable @MainActor () -> Void) {
            beginCount += 1
            self.onExpiry = onExpiry
        }

        func end() {
            guard onExpiry != nil else { return }
            endCount += 1
            onExpiry = nil
        }

        /// What `UIApplication` calls when it is about to suspend the process.
        func expire() {
            let handler = onExpiry
            end()
            handler?()
        }
    }

    private func makeStore() -> InterruptedOperationStore {
        InterruptedOperationStore(
            baseDir: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    @Test("Backgrounding with an operation in flight asks for time to finish it")
    func backgroundingTakesTheAssertion() async throws {
        let assertion = AssertionSpy()
        let gate = AsyncGate()
        let center = ActivityCenter(backgroundTask: assertion)
        let running = Task {
            try await center.run(title: "Indexing…", kind: .reindex) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the operation is registered") { !center.operations.isEmpty }

        center.continueInBackground()
        #expect(assertion.beginCount == 1)

        await gate.open()
        #expect(try await running.value == 1)
    }

    @Test("Backgrounding an idle app asks for nothing")
    func idleBackgroundingTakesNoAssertion() {
        let assertion = AssertionSpy()
        ActivityCenter(backgroundTask: assertion).continueInBackground()

        #expect(assertion.beginCount == 0)
    }

    @Test("Expiry cancels the operation and leaves the next launch an interrupted record")
    func expiryCancelsAndMarksTheRecord() async throws {
        let store = makeStore()
        let assertion = AssertionSpy()
        let codebaseID = UUID()
        let gate = AsyncGate()
        let center = ActivityCenter(store: store, backgroundTask: assertion)
        let running = Task {
            try await center.run(
                title: "Indexing…", kind: .reindex, subject: .codebase(codebaseID),
                resumption: .reindex(codebaseID: codebaseID)
            ) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the operation is registered") { center.isBusy(.codebase(codebaseID)) }
        center.continueInBackground()

        assertion.expire()
        await gate.open()

        #expect(try await running.value == nil)
        #expect(
            center.interruptedOperation(forCodebase: codebaseID)?.resumption == .reindex(codebaseID: codebaseID))
        await center.flushPersistence()
        #expect(
            ActivityCenter(store: store).interruptedOperation(forCodebase: codebaseID)?.resumption
                == .reindex(codebaseID: codebaseID))
    }

    @Test("A cancel the user asked for still leaves nothing to report")
    func userCancellationIsNotAnInterruption() async throws {
        let store = makeStore()
        let codebaseID = UUID()
        let gate = AsyncGate()
        let center = ActivityCenter(store: store, backgroundTask: AssertionSpy())
        let running = Task {
            try await center.run(
                title: "Indexing…", kind: .reindex, subject: .codebase(codebaseID),
                resumption: .reindex(codebaseID: codebaseID)
            ) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the operation is registered") { center.isBusy(.codebase(codebaseID)) }
        center.continueInBackground()

        let operation = try #require(center.operations.first)
        center.cancel(operation.id)
        await gate.open()

        #expect(try await running.value == nil)
        #expect(center.interruptedOperation(forCodebase: codebaseID) == nil)
        await center.flushPersistence()
        #expect(ActivityCenter(store: store).interruptedOperations.isEmpty)
    }

    @Test("Work that finishes while the app is away gives the time back")
    func finishingReleasesTheAssertion() async throws {
        let assertion = AssertionSpy()
        let gate = AsyncGate()
        let center = ActivityCenter(backgroundTask: assertion)
        let running = Task {
            try await center.run(title: "Indexing…", kind: .reindex) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the operation is registered") { !center.operations.isEmpty }
        center.continueInBackground()

        await gate.open()
        #expect(try await running.value == 1)

        try await Eventually().waitUntil("the assertion is released") { !assertion.isHeld }
        #expect(assertion.endCount == 1)
    }

    @Test("Coming back to the foreground gives the time back")
    func returningToTheForegroundReleasesTheAssertion() async throws {
        let assertion = AssertionSpy()
        let gate = AsyncGate()
        let center = ActivityCenter(backgroundTask: assertion)
        let running = Task {
            try await center.run(title: "Indexing…", kind: .reindex) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the operation is registered") { !center.operations.isEmpty }
        center.continueInBackground()

        center.stopContinuingInBackground()
        #expect(assertion.endCount == 1)
        #expect(!assertion.isHeld)

        await gate.open()
        #expect(try await running.value == 1)
    }
}
