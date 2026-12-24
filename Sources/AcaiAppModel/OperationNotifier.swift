import Foundation

/// Announces work finished while the user was elsewhere; the first one to start asks for permission.
@MainActor
public final class OperationNotifier {
    private let scheduler: any OperationNotificationScheduling
    private let isFrontmost: @MainActor () -> Bool
    private var authorization: Task<Bool, Never>?
    /// Each notice awaits the one before it, so they arrive in the order they finished.
    private var lastPost: Task<Void, Never>?
    /// Codebases whose clone was announced; the index that follows it says nothing more.
    private var announcedClones: Set<UUID> = []

    public init(
        scheduler: any OperationNotificationScheduling,
        isFrontmost: @escaping @MainActor () -> Bool
    ) {
        self.scheduler = scheduler
        self.isFrontmost = isFrontmost
    }

    public func started(_ operation: NotifiableOperation) {
        guard authorization == nil else { return }
        let scheduler = scheduler
        authorization = Task { await scheduler.requestAuthorization() }
    }

    /// `outcome` is `nil` for a cancelled operation.
    public func finished(_ operation: NotifiableOperation, outcome: OperationCompletionNotice.Outcome?) {
        let followsClone = operation.work == .reindex && announcedClones.remove(operation.codebaseID) != nil
        guard let outcome, !followsClone, !isFrontmost(), let authorization else { return }
        if operation.work == .clone, outcome == .succeeded {
            announcedClones.insert(operation.codebaseID)
        }
        let notice = OperationCompletionNotice(operation: operation, outcome: outcome)
        let scheduler = scheduler
        let previous = lastPost
        lastPost = Task {
            await previous?.value
            guard await authorization.value else { return }
            await scheduler.post(notice)
        }
    }

    /// Awaits the permission answer and the notices handed over; tests read the scheduler after this.
    public func flushPending() async {
        _ = await authorization?.value
        await lastPost?.value
    }
}
