import Foundation
import Testing
import AcaiTestSupport
@testable import AcaiCore

@Suite("ACAI_HOME")
struct AcaiHomeTests {
    private let home = TemporaryAcaiHome.current

    private let fingerprint = CodeStateFingerprint.fileSystem(
        latestModification: Date(timeIntervalSince1970: 1000), fileCount: 1, contentDigest: 42)

    @Test func acaiTestSupportAndAcaiCoreAgreeOnTheVariableName() {
        #expect(TemporaryAcaiHome.environmentVariable == AcaiConstants.homeDirectoryVariable)
    }

    @Test func theStoreResolvesUnderTheVariableRatherThanTheRealHome() {
        let constants = AcaiConstants.standard
        #expect(constants.baseDirectory.standardizedFileURL.path == home.directory.standardizedFileURL.path)
        #expect(constants.analysisDirectory.standardizedFileURL.path == home.analysisDirectory.standardizedFileURL.path)
        #expect(constants.baseDirectory.standardizedFileURL.path != constants.defaultBaseDirectory.path)
    }

    @Test func aDefaultConstructedStoreWritesUnderTheVariable() throws {
        let written = try AnalysisStore.standard.write(
            CodeArtifact(metadata: .init(sourceLanguage: .swift, filePaths: ["Foo.swift"], toolVersion: "1.0.0")),
            sourcePath: "/tmp/acai-home-tests-\(UUID().uuidString)",
            fingerprint: fingerprint)
        defer { try? FileManager.default.removeItem(at: written) }

        #expect(written.path.hasPrefix(home.analysisDirectory.path))
        #expect(!written.path.hasPrefix(AcaiConstants.standard.defaultBaseDirectory.path))
    }
}
