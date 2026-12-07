import Foundation

/// Announces work the user started that finished while they were elsewhere. Work that ends with the
/// app in front of them says nothing — the activity list already shows it.
///
/// **Permission:** the first notifiable operation to start is what asks, so nothing is requested at
/// launch or before the user has done anything that could produce a notification. Each completion
/// awaits that one answer, so an operation shorter than the prompt is still announced.
@MainActor
public final class OperationNotifier {
    private let scheduler: any OperationNotificationScheduling
    private let isFrontmost: @MainActor () -> Bool
    private var authorization: Task<Bool, Never>?
    /// Each notice awaits the one before it, so they arrive in the order they finished.
    private var lastPost: Task<Void, Never>?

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

    /// A cancelled operation reaches no outcome and is never announced.
    public func finished(_ operation: NotifiableOperation, outcome: OperationCompletionNotice.Outcome) {
        guard !isFrontmost(), let authorization else { return }
        let notice = OperationCompletionNotice(operation: operation, outcome: outcome)
        let scheduler = scheduler
        let previous = lastPost
        lastPost = Task {
            await previous?.value
            guard await authorization.value else { return }
            await scheduler.post(notice)
        }
    }

    /// Awaits the permission answer and every notice handed over so far; tests read the scheduler
    /// only after this.
    public func flushPending() async {
        _ = await authorization?.value
        await lastPost?.value
    }
}
