import Foundation
import Testing
@testable import AcaiAppModel

@MainActor
private final class RecordingScheduler: OperationNotificationScheduling {
    var grants: Bool
    /// Recorded only after yielding, so a notice posted without waiting for it overtakes it.
    var slowWork: NotifiableOperation.Work?
    private(set) var authorizationRequests = 0
    private(set) var posted: [OperationCompletionNotice] = []

    init(grants: Bool = true) {
        self.grants = grants
    }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return grants
    }

    func post(_ notice: OperationCompletionNotice) async {
        if notice.operation.work == slowWork {
            for _ in 0..<50 { await Task.yield() }
        }
        posted.append(notice)
    }
}

@Suite("Finished-operation notifications")
@MainActor
struct OperationNotifierTests {
    private let projectID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let codebaseID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

    private func operation(_ work: NotifiableOperation.Work = .reindex) -> NotifiableOperation {
        NotifiableOperation(work: work, projectID: projectID, codebaseID: codebaseID, codebaseName: "Açaí")
    }

    private func notifier(_ scheduler: RecordingScheduler, frontmost: Bool) -> OperationNotifier {
        OperationNotifier(scheduler: scheduler, isFrontmost: { frontmost })
    }

    @Test func nothingIsRequestedUntilAnOperationStarts() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 0)
        #expect(scheduler.posted.isEmpty)
    }

    @Test func theFirstOperationToStartAsksForPermissionOnce() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation())
        notifier.started(operation(.clone))
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 1)
    }

    @Test func anOperationFinishingWhileTheAppIsInFrontIsNotAnnounced() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: true)
        notifier.started(operation())
        notifier.finished(operation(), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.posted.isEmpty)
    }

    @Test(arguments: [OperationCompletionNotice.Outcome.succeeded, .failed])
    func anOperationFinishingWhileTheAppIsAwayIsAnnounced(_ outcome: OperationCompletionNotice.Outcome) async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation())
        notifier.finished(operation(), outcome: outcome)
        await notifier.flushPending()
        #expect(scheduler.posted.count == 1)
        #expect(scheduler.posted.first?.outcome == outcome)
        #expect(scheduler.posted.first?.operation.codebaseName == "Açaí")
    }

    @Test func actingOnTheNoticeAddressesTheCodebaseItself() async throws {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation(.clone))
        notifier.finished(operation(.clone), outcome: .succeeded)
        await notifier.flushPending()
        let notice = try #require(scheduler.posted.first)
        #expect(notice.address == .codebase(codebaseID))
        #expect(notice.address.url.absoluteString == "acai://codebase/44444444-4444-4444-4444-444444444444")
    }

    @Test func actingOnAFailedCloneAddressesTheProjectItWasFor() async throws {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation(.clone))
        notifier.finished(operation(.clone), outcome: .failed)
        await notifier.flushPending()
        let notice = try #require(scheduler.posted.first)
        #expect(notice.address == .project(projectID))
        #expect(notice.address.url.absoluteString == "acai://project/33333333-3333-3333-3333-333333333333")
    }

    @Test(arguments: [OperationCompletionNotice.Outcome.succeeded, .failed])
    func theIndexFollowingAnAnnouncedCloneIsNotAnnouncedAgain(_ outcome: OperationCompletionNotice.Outcome) async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation(.clone))
        notifier.finished(operation(.clone), outcome: .succeeded)
        notifier.started(operation(.reindex))
        notifier.finished(operation(.reindex), outcome: outcome)
        notifier.started(operation(.reindex))
        notifier.finished(operation(.reindex), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.clone, .reindex])
    }

    @Test func aCancelledIndexAfterACloneLeavesTheNextIndexAnnounced() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation(.clone))
        notifier.finished(operation(.clone), outcome: .succeeded)
        notifier.started(operation(.reindex))
        notifier.finished(operation(.reindex), outcome: nil)
        notifier.started(operation(.reindex))
        notifier.finished(operation(.reindex), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.clone, .reindex])
    }

    @Test func aFailedCloneLeavesTheNextIndexAnnounced() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation(.clone))
        notifier.finished(operation(.clone), outcome: .failed)
        notifier.started(operation(.reindex))
        notifier.finished(operation(.reindex), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.clone, .reindex])
    }

    @Test func aRefusalIsRespectedSilently() async {
        let scheduler = RecordingScheduler(grants: false)
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation())
        notifier.finished(operation(), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 1)
        #expect(scheduler.posted.isEmpty)
    }

    @Test func anOperationThatNeverStartedThroughTheNotifierIsNotAnnounced() async {
        let scheduler = RecordingScheduler()
        let notifier = notifier(scheduler, frontmost: false)
        notifier.finished(operation(), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 0)
        #expect(scheduler.posted.isEmpty)
    }

    @Test func noticesArriveInTheOrderTheyFinished() async {
        let scheduler = RecordingScheduler()
        scheduler.slowWork = .reindex
        let notifier = notifier(scheduler, frontmost: false)
        notifier.started(operation())
        notifier.finished(operation(.reindex), outcome: .succeeded)
        notifier.finished(operation(.clone), outcome: .failed)
        notifier.finished(operation(.exportAtlas), outcome: .succeeded)
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.reindex, .clone, .exportAtlas])
    }
}
