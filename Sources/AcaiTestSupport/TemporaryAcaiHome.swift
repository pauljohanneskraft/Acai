import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A temporary store location for a test process. Reading ``current`` points `ACAI_HOME` at a fresh
/// directory under the system temp directory, so a test that goes through `AnalysisStore.standard`
/// — or any other default resolved from `AcaiConstants` — writes there instead of the developer's
/// own `~/.acai`.
///
/// The redirection happens in the initializer of a global, so `swift_once` runs it exactly once
/// however many suites in a parallel run ask for it, and `setenv` never races a concurrent read.
public struct TemporaryAcaiHome: Sendable {
    public static let current = TemporaryAcaiHome()

    /// Spelled here rather than imported, because this target stays a leaf. `AcaiHomeTests` pins it
    /// to `AcaiConstants.homeDirectoryVariable`.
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
