import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A store of its own for a test process: reading ``current`` points `ACAI_HOME` at a fresh temporary
/// directory, so a test that goes through a default writes there and not into the developer's `~/.acai`.
public struct TemporaryAcaiHome: Sendable {
    /// A global, so `swift_once` performs the `setenv` once and serialises it against a parallel run.
    public static let current = TemporaryAcaiHome()

    /// Spelled here rather than imported, because this target stays a leaf; `AcaiHomeTests` pins the two.
    public static let environmentVariable = "ACAI_HOME"

    public let directory: URL

    /// Where analyses written through a default-constructed store land.
    public var analysisDirectory: URL {
        directory.appendingPathComponent("analysis", isDirectory: true)
    }

    private init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "acai-test-home-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        setenv(Self.environmentVariable, directory.path, 1)
    }
}
