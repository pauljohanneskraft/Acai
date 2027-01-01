import AcaiCore
import AcaiTestSupport
import Foundation
@testable import AcaiMCP

struct TreeReadCountingAnalyzer: ProjectAnalyzer {
    let treeReadCount = Locked(0)
    let editAfterTreeRead = Locked<(@Sendable () -> Void)?>(nil)
    private let service = AnalysisService(parsers: [CountingFixtureParser()])

    func sourceTreeState(
        of directory: URL, allowedLanguages: [CodeArtifact.SourceLanguage]
    ) -> SourceTreeState {
        treeReadCount.withValue { $0 += 1 }
        let state = service.sourceTreeState(of: directory, allowedLanguages: allowedLanguages)
        editAfterTreeRead.value?()
        return state
    }

    func analyzeProject(
        at rootURL: URL, allowedLanguages: [CodeArtifact.SourceLanguage], reusing cache: AnalysisCache
    ) async throws -> CodeArtifact {
        try await service.analyzeProject(at: rootURL, allowedLanguages: allowedLanguages, reusing: cache)
    }
}
