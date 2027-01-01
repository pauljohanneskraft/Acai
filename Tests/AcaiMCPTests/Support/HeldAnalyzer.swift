import AcaiCore
import AcaiTestSupport
import Foundation
@testable import AcaiMCP

/// Analyzes for real, but only once the gate opens, even when cancelled, so a test decides what happens meanwhile.
struct HeldAnalyzer: ProjectAnalyzer {
    let gate = AsyncGate()
    private let service = AnalysisService(parsers: [CountingFixtureParser()])

    func sourceTreeFingerprint(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> CodeStateFingerprint {
        service.sourceTreeFingerprint(of: directory, allowedLanguages: allowedLanguages)
    }

    func analyzeProject(
        at rootURL: URL, allowedLanguages: [CodeArtifact.SourceLanguage], reusing cache: AnalysisCache
    ) async throws -> CodeArtifact {
        try await Task { try await gate.wait(timeout: .seconds(30)) }.value
        return try await service.analyzeProject(at: rootURL, allowedLanguages: allowedLanguages, reusing: cache)
    }
}
