import CAcaiTestHome
import Foundation

/// The store a test process writes to through every default, in place of the developer's `~/.acai`.
public struct TemporaryAcaiHome: Sendable {
    public static let current = TemporaryAcaiHome()

    public let directory: URL

    public var analysisDirectory: URL {
        directory.appendingPathComponent("analysis", isDirectory: true)
    }

    private init() {
        let path = String(cString: acai_test_home())
        precondition(!path.isEmpty, "CAcaiTestHome's constructor did not run, so ACAI_HOME is not redirected")
        directory = URL(fileURLWithPath: path, isDirectory: true)
    }
}
