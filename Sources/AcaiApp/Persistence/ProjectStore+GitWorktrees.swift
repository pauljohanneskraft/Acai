import Foundation

extension ProjectStore {
    /// Codebases the app cloned from GitHub — the ones the signed-in account's token reaches.
    var gitHubBackedCodebaseCount: Int {
        projects.flatMap(\.codebases).filter { codebase in
            guard codebase.managedCheckout != nil, case .github = codebase.repository?.host else { return false }
            return true
        }.count
    }

    /// Stable and unique per codebase, so it can't collide with a branch/worktree name a user
    /// might otherwise pick.
    func gitWorktreeName(for codebaseID: UUID) -> String {
        "codebase-\(codebaseID.uuidString)"
    }

    func gitWorktreeURL(for codebaseID: UUID) -> URL {
        gitWorktreesDir.appendingPathComponent(codebaseID.uuidString, isDirectory: true)
    }
}
