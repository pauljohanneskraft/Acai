/// The check itself is recomputed from the codebase artifact each time the report is opened, so
/// only the rules-file location is stored.
public struct QualityCheckConfiguration: Codable, Hashable, Sendable {
    public let rulesPath: String
    /// `nil` for app-managed files (always inside the app's own sandbox, no bookmark needed) and
    /// on macOS.
    public var securityScopedBookmark: SecurityScopedBookmark?

    public init(rulesPath: String, securityScopedBookmark: SecurityScopedBookmark? = nil) {
        self.rulesPath = rulesPath
        self.securityScopedBookmark = securityScopedBookmark
    }
}
