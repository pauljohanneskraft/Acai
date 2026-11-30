import ArgumentParser
import Foundation
import Testing
import AcaiCore
import AcaiTestSupport
@testable import AcaiCLI

@Suite("`acai store` under ACAI_HOME", .timeLimit(.minutes(2)))
struct StoreUnderAcaiHomeTests {
    /// Read before the command runs, so `AnalysisStore.standard` inside `store` resolves under the
    /// temporary home rather than the developer's own.
    private let home = TemporaryAcaiHome.current

    @Test func storeWritesUnderTheRedirectedHomeAndListReadsItBack() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            try CLITestSupport.writeSampleSwiftSource(in: directory)
            let name = "acai-home-\(UUID().uuidString)"
            let root = try AcaiCommand.parseAsRoot(["store", name, directory.path])
            var command = try #require(root as? AcaiCommand.Store)
            try await command.run()

            let written = home.analysisDirectory.appendingPathComponent("\(name).json")
            defer { try? FileManager.default.removeItem(at: written) }
            #expect(FileManager.default.fileExists(atPath: written.path))
            #expect(!written.path.hasPrefix(AcaiConstants.standard.defaultBaseDirectory.path))
            #expect(AnalysisStore.standard.lookup(named: name) != .absent)
        }
    }
}
