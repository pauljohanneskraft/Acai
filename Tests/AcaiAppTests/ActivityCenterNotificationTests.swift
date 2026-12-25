import AcaiAppModel
import AcaiTestSupport
import Foundation
import Testing
@testable import AcaiApp

@MainActor
private final class RecordingScheduler: OperationNotificationScheduling {
    private(set) var authorizationRequests = 0
    private(set) var posted: [OperationCompletionNotice] = []

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return true
    }

    func post(_ notice: OperationCompletionNotice) async {
        posted.append(notice)
    }
}

@Suite("Activity notifications", .timeLimit(.minutes(1)))
@MainActor
struct ActivityCenterNotificationTests {
    private struct Failure: Error {}

    private let projectID = UUID()
    private let codebaseID = UUID()
    private let scheduler = RecordingScheduler()
    private let center = ActivityCenter()
    private let notifier: OperationNotifier

    init() {
        notifier = OperationNotifier(scheduler: scheduler, isFrontmost: { false })
        center.notifier = notifier
        let projectID = projectID
        center.locateCodebase = { _ in (projectID: projectID, name: "widgets") }
    }

    private func reindex(_ operation: @escaping @Sendable () async throws -> Int = { 1 }) async throws -> Int? {
        try await center.run(
            title: "Indexing…", kind: .reindex, subject: .codebase(codebaseID),
            resumption: .reindex(codebaseID: codebaseID), operation)
    }

    private func clone() async throws {
        let request = InterruptedOperationRecord.RemoteCloneRequest(
            projectID: projectID, codebaseID: codebaseID, name: "widgets",
            remoteURL: URL(fileURLWithPath: "/tmp/widgets.git"), ref: "main", refKind: .branch,
            latestSnapshotOnly: false)
        _ = try await center.run(
            title: "Cloning…", kind: .gitClone, subject: .codebase(codebaseID), resumption: .clone(request)
        ) { 1 }
    }

    private func cancelledReindex() async throws {
        let gate = AsyncGate()
        let running = Task { try await reindex { await gate.wait(); return 1 } }
        try await Eventually().waitUntil("the reindex is registered") { !center.operations.isEmpty }
        center.operations.first.map { center.cancel($0.id) }
        await gate.open()
        #expect(try await running.value == nil)
    }

    @Test func aCancelledOperationIsNotAnnounced() async throws {
        try await cancelledReindex()
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 1)
        #expect(scheduler.posted.isEmpty)
    }

    @Test func anOperationThatThrowsIsAnnouncedAsFailed() async throws {
        await #expect(throws: Failure.self) { try await reindex { throw Failure() } }
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.outcome) == [.failed])
        #expect(scheduler.posted.first?.address == .codebase(codebaseID))
    }

    @Test func aPullIsNeverAnnounced() async throws {
        _ = try await center.run(
            title: "Fetching…", kind: .gitFetch, subject: .codebase(codebaseID),
            resumption: .pull(codebaseID: codebaseID)
        ) { 1 }
        await notifier.flushPending()
        #expect(scheduler.authorizationRequests == 0)
        #expect(scheduler.posted.isEmpty)
    }

    @Test func addingARemoteIsAnnouncedOnceForItsCloneAndIndex() async throws {
        try await clone()
        _ = try await reindex()
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.clone])
    }

    @Test func aCancelledIndexAfterACloneLeavesTheNextIndexAnnounced() async throws {
        try await clone()
        try await cancelledReindex()
        _ = try await reindex()
        await notifier.flushPending()
        #expect(scheduler.posted.map(\.operation.work) == [.clone, .reindex])
    }
}
