import AcaiTestSupport
import Foundation
import Observation
import Testing
@testable import AcaiApp

@Suite("ActivityCenter observation", .timeLimit(.minutes(1)))
@MainActor
struct ActivityCenterObservationTests {
    @Test("Discarding an interrupted record notifies observers of that list alone")
    func observersAreNotifiedPerProperty() throws {
        let store = InterruptedOperationStore(
            baseDir: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let interrupted = InterruptedOperationRecord(
            id: UUID(), kind: .reindex, resumption: .reindex(codebaseID: UUID()), startedAt: Date())
        try store.save(ActivityLedger(interrupted: [interrupted]))
        let center = ActivityCenter(store: store)
        let operationsNotified = Locked(false)
        let interruptedNotified = Locked(false)
        withObservationTracking { _ = center.operations } onChange: { operationsNotified.value = true }
        withObservationTracking { _ = center.interruptedOperations } onChange: { interruptedNotified.value = true }

        center.discardInterruptedOperation(interrupted.id)

        #expect(interruptedNotified.value)
        #expect(!operationsNotified.value)
    }

    @Test("Starting work that resolves an interrupted record notifies observers of isRedoing")
    func startingARedoNotifiesIsRedoingObservers() async throws {
        let center = ActivityCenter()
        let resumption = InterruptedOperationRecord.Resumption.reindex(codebaseID: UUID())
        let record = InterruptedOperationRecord(id: UUID(), kind: .reindex, resumption: resumption, startedAt: Date())
        let redoingNotified = Locked(false)
        withObservationTracking { _ = center.isRedoing(record) } onChange: { redoingNotified.value = true }
        let gate = AsyncGate()

        let task = Task {
            try await center.run(title: "Indexing…", kind: .reindex, resumption: resumption) {
                await gate.wait()
                return 1
            }
        }
        try await Eventually().waitUntil("the redo is in flight") { center.isRedoing(record) }

        #expect(redoingNotified.value)
        await gate.open()
        _ = try await task.value
    }
}
