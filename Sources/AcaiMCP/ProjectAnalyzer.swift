import AcaiCore
import Foundation

protocol ProjectAnalyzer: Sendable {
    func sourceTreeState(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> SourceTreeState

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
