import Foundation

public struct AcaiConstants: Sendable {
    public static let standard = AcaiConstants()

    /// Ceiling, in bytes, on a source file the analyzer will read. A larger file is skipped and
    /// recorded as a `.skipped` ``ParseDiagnostic`` carrying its size, so it shows up in the health
    /// report rather than silently costing memory and parse time.
    ///
    /// The default is generous — an ordinary hand-written source file is orders of magnitude
    /// smaller — and exists to bound the pathological case: a bundled `.js`, a vendored single-file
    /// library or a generated file that escaped every exclusion, read whole into a `String`.
    public let maximumSourceFileBytes: Int

    /// Ceiling, in bytes, on the parsed files kept for reuse, leaving out those a named analysis holds.
    public let maximumStoredFragmentBytes: Int

    public init(
        maximumSourceFileBytes: Int = 2 * 1024 * 1024,
        maximumStoredFragmentBytes: Int = 1024 * 1024 * 1024
    ) {
        self.maximumSourceFileBytes = maximumSourceFileBytes
        self.maximumStoredFragmentBytes = maximumStoredFragmentBytes
    }

    /// Relocates the whole store.
    public static let homeDirectoryVariable = "ACAI_HOME"

    public var baseDirectory: URL {
        guard let override = ProcessInfo.processInfo.environment[Self.homeDirectoryVariable],
              !override.isEmpty else {
            return defaultBaseDirectory
        }
        return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
    }

    public var defaultBaseDirectory: URL {
        #if os(macOS)
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".acai")
        #else
        (try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory.appendingPathComponent("acai", isDirectory: true)
        #endif
    }

    public var analysisDirectory: URL {
        baseDirectory.appendingPathComponent("analysis")
    }

    public var fragmentStoreDirectory: URL {
        baseDirectory.appendingPathComponent("cache", isDirectory: true)
    }

    /// Directories skipped while collecting sources regardless of language. Only the universal
    /// version-control directory lives here; each language's build-output/dependency directories
    /// (`node_modules`, `Pods`, `target`, …) come from its `LanguageConfiguration.excludedDirectories`
    /// and are unioned in by the composition root.
    public let defaultExcludedSourceDirectories: Set<String> = [".git"]

    /// Directory names that hold stand-in or third-party projects rather than the codebase under
    /// analysis, so a manifest inside one is not a project root. Matched on the name alone, without
    /// regard to case. These are generic repository conventions, not any one language's: a manifest
    /// under `Fixtures/` is a fixture whichever build system wrote it.
    ///
    /// This governs root *discovery* only. Such a directory is still collected when a root above it
    /// claims it as a source directory, and analysing one directly still works — what it cannot do is
    /// become a root of its own while a real project is being walked.
    public let defaultNonRootDirectories: Set<String> = [
        "fixtures", "testdata", "test-data", "testfixtures",
        "third_party", "thirdparty", "vendor", "vendored"
    ]

    /// The release version: `acai --version`, the MCP server's `initialize`, and every artifact's metadata.
    public let toolVersion = "1.0.0"
}
