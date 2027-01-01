import Foundation
import SwiftGitX
import libgit2

/// A user-facing wrapper for every failure `AcaiGit` throws. `SwiftGitX`'s own `SwiftGitXError`
/// doesn't conform to `LocalizedError`, so callers relying on `error.localizedDescription` would
/// otherwise see a generic message instead of the real one.
struct GitFailure: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

extension SwiftGitXError {
    /// Wraps this error with `context` prefixed onto libgit2's own message, so the result reads as
    /// a full sentence (e.g. "Couldn't clone the repository: repository not found").
    func asFailure(_ context: String) -> GitFailure {
        GitFailure(message: "\(context): \(message)")
    }
}

/// libgit2's message for the latest failed call on this thread, so create it right after that call.
struct LastLibgit2Error {
    private let text = git_error_last()?.pointee.message.map { String(cString: $0) }

    func message(for context: String) -> String {
        text.map { "\(context): \($0)" } ?? context
    }
}
