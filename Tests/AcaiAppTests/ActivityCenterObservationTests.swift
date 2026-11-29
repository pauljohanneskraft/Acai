import AcaiTestSupport
import Foundation
import Observation
import Testing
@testable import AcaiApp

/// `ActivityCenter` is `@Observable`, so a view reading one of its lists must not be invalidated by a
/// change to the other.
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
}
