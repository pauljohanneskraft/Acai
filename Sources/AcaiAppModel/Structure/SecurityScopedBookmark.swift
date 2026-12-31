import Foundation

/// A security-scoped bookmark for a directory or file the user granted access to via a system file
/// picker (`.fileImporter`), so that access survives relaunch under App Sandbox rules. Both the
/// macOS and the iOS app are sandboxed.
public struct SecurityScopedBookmark: Codable, Hashable, Sendable {
    public var data: Data

    public init(data: Data) {
        self.data = data
    }
}
