import Foundation

public struct NotifiableOperation: Equatable, Sendable {
    /// Only work the user plausibly leaves the app during; a pull or a ref switch is over first.
    public enum Work: String, Equatable, Sendable, CaseIterable {
        case reindex
        case clone
        case exportAtlas
    }

    public var work: Work
    public var projectID: UUID
    public var codebaseID: UUID
    /// Taken as the operation starts: a clone's codebase does not exist until it has succeeded.
    public var codebaseName: String

    public init(work: Work, projectID: UUID, codebaseID: UUID, codebaseName: String) {
        self.work = work
        self.projectID = projectID
        self.codebaseID = codebaseID
        self.codebaseName = codebaseName
    }
}

public struct OperationCompletionNotice: Equatable, Sendable {
    public enum Outcome: String, Equatable, Sendable {
        case succeeded
        case failed
    }

    public var operation: NotifiableOperation
    public var outcome: Outcome

    /// A failed clone added no codebase, so it lands on the project the clone was meant for.
    public var address: AppAddress {
        operation.work == .clone && outcome == .failed ? .project(operation.projectID) : .codebase(operation.codebaseID)
    }

    public init(operation: NotifiableOperation, outcome: Outcome) {
        self.operation = operation
        self.outcome = outcome
    }
}

@MainActor
public protocol OperationNotificationScheduling: Sendable {
    /// `false` once the user has refused; a refusal is respected silently.
    func requestAuthorization() async -> Bool
    func post(_ notice: OperationCompletionNotice) async
}
