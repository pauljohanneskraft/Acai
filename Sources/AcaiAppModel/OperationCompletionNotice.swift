import Foundation

/// Work the user started that is worth telling them about once it ends, named as the notification
/// will name it.
public struct NotifiableOperation: Equatable, Sendable {
    /// Only work the user plausibly leaves the app during — a pull or a ref switch is over before
    /// they could.
    public enum Work: String, Equatable, Sendable, CaseIterable {
        case reindex
        case clone
        case exportAtlas
    }

    public var work: Work
    public var codebaseID: UUID
    /// Taken as the operation starts: a clone's codebase does not exist until it has succeeded.
    public var codebaseName: String

    public init(work: Work, codebaseID: UUID, codebaseName: String) {
        self.work = work
        self.codebaseID = codebaseID
        self.codebaseName = codebaseName
    }
}

/// A finished operation as the user hears about it while the app is not in front of them.
public struct OperationCompletionNotice: Equatable, Sendable {
    public enum Outcome: String, Equatable, Sendable {
        case succeeded
        case failed
    }

    public var operation: NotifiableOperation
    public var outcome: Outcome

    /// Where acting on the notification lands: the codebase the work was for, never the app's front
    /// door. A failed clone addresses the codebase it would have added.
    public var address: AppAddress { .codebase(operation.codebaseID) }

    public init(operation: NotifiableOperation, outcome: Outcome) {
        self.operation = operation
        self.outcome = outcome
    }
}

/// Where `OperationNotifier` hands a notice to the system's notification centre.
@MainActor
public protocol OperationNotificationScheduling: Sendable {
    /// `false` once the user has refused; a refusal is respected silently.
    func requestAuthorization() async -> Bool
    func post(_ notice: OperationCompletionNotice) async
}
