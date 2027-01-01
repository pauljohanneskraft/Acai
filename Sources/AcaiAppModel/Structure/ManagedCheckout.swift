import Foundation

/// Marks a `Codebase` whose folder the app cloned and owns: a linked worktree of the shared clone
/// of `Codebase.repository.remoteURL`, at `Codebase.repository.ref`. Host-neutral — which service
/// hosts the remote is derived from its URL, never stored.
public struct ManagedCheckout: Codable, Hashable, Sendable {
    public enum RefKind: String, Codable, Hashable, Sendable {
        case branch
        case tag
    }

    /// Disambiguates a branch and a tag sharing `Codebase.repository.ref`'s name.
    public var refKind: RefKind
    public var lastSyncedCommitSHA: String?
    public var lastSyncedAt: Date?

    public init(refKind: RefKind = .branch, lastSyncedCommitSHA: String? = nil, lastSyncedAt: Date? = nil) {
        self.refKind = refKind
        self.lastSyncedCommitSHA = lastSyncedCommitSHA
        self.lastSyncedAt = lastSyncedAt
    }
}
