import AcaiTestSupport
import Foundation
import Testing
@testable import AcaiApp

@MainActor
final class BackgroundAssertionSpy: BackgroundTaskAsserting {
    private(set) var beginCount = 0
    private(set) var endCount = 0
    private var onExpiry: (@Sendable @MainActor () -> Void)?
    var onEnd: (() -> Void)?

    var isHeld: Bool { onExpiry != nil }

    func begin(onExpiry: @escaping @Sendable @MainActor () -> Void) {
        beginCount += 1
        self.onExpiry = onExpiry
    }

    func end() {
        guard onExpiry != nil else { return }
        onEnd?()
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

@Suite("Background continuation", .timeLimit(.minutes(1)))
@MainActor
struct ActivityBackgroundContinuationTests {
    private func makeStore() -> InterruptedOperationStore {
        InterruptedOperationStore(
            baseDir: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    @Test("Backgrounding with an operation in flight asks for time to finish it")
    func backgroundingTakesTheAssertion() async throws {
        let assertion = BackgroundAssertionSpy()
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
        let assertion = BackgroundAssertionSpy()
        ActivityCenter(backgroundTask: assertion).continueInBackground()

        #expect(assertion.beginCount == 0)
    }

    @Test("Expiry cancels the operation and leaves the next launch an interrupted record")
    func expiryCancelsAndMarksTheRecord() async throws {
        let store = makeStore()
        let assertion = BackgroundAssertionSpy()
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
        let center = ActivityCenter(store: store, backgroundTask: BackgroundAssertionSpy())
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
        let assertion = BackgroundAssertionSpy()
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
        let assertion = BackgroundAssertionSpy()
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

    @Test("Operations chained in one user action keep the time between them")
    func chainedOperationsKeepTheAssertion() async throws {
        let assertion = BackgroundAssertionSpy()
        let firstGate = AsyncGate()
        let secondGate = AsyncGate()
        let center = ActivityCenter(backgroundTask: assertion)
        let action = Task {
            await center.performUserAction {
                _ = try? await center.run(title: "Cloning…", kind: .gitClone) {
                    await firstGate.wait()
                    return 1
                }
                return try? await center.run(title: "Indexing…", kind: .reindex) {
                    await secondGate.wait()
                    return 2
                }
            }
        }
        try await Eventually().waitUntil("the clone is registered") { center.operations.first?.kind == .gitClone }
        center.continueInBackground()

        await firstGate.open()
        try await Eventually().waitUntil("the index is registered") { center.operations.first?.kind == .reindex }
        #expect(assertion.isHeld)
        #expect(assertion.endCount == 0)

        await secondGate.open()
        #expect(await action.value == 2)
        #expect(!assertion.isHeld)
    }

    @Test("The time is given back only once the finished work is written down")
    func releaseWaitsForTheLedgerWrite() async throws {
        let store = makeStore()
        let assertion = BackgroundAssertionSpy()
        let codebaseID = UUID()
        let gate = AsyncGate()
        var inFlightOnDiskAtRelease: Int?
        assertion.onEnd = { inFlightOnDiskAtRelease = store.load().inFlight.count }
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
        await center.flushPersistence()
        #expect(store.load().inFlight.count == 1)
        center.continueInBackground()

        await gate.open()
        #expect(try await running.value == 1)
        #expect(inFlightOnDiskAtRelease == 0)
    }
}
