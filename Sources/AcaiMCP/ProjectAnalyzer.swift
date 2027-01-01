import AcaiCore
import Foundation

protocol ProjectAnalyzer: Sendable {
    func sourceTreeFingerprint(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> CodeStateFingerprint

    func analyzeProject(
        at rootURL: URL, allowedLanguages: [CodeArtifact.SourceLanguage], reusing cache: AnalysisCache
    ) async throws -> CodeArtifact
}

extension AnalysisService: ProjectAnalyzer {
    func analyzeProject(
        at rootURL: URL, allowedLanguages: [CodeArtifact.SourceLanguage], reusing cache: AnalysisCache
    ) async throws -> CodeArtifact {
        try await analyzeProject(
            at: rootURL, allowedLanguages: allowedLanguages, respectingGitignore: true, reusing: cache)
    }
}
