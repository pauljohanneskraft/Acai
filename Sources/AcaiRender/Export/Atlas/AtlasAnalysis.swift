import AcaiCore
import AcaiDiagram
import AcaiQuality
import Foundation

/// The rules' `includeGenerated` governs every section, not just the quality report.
public struct AtlasAnalysis {
    public let metrics: CodeMetrics
    public let findings: [AtlasFinding]

    public init(
        artifact rawArtifact: CodeArtifact, rules: QualityRules, languages: LanguageConfigurationResolver
    ) {
        let artifact = rules.includeGenerated
            ? rawArtifact
            : rawArtifact.filteringGeneratedTypes(using: languages)
        let index = ArtifactIndex(types: artifact.types)
        self.metrics = artifact.computeMetrics(index: index)
        self.findings = AtlasFindings(
            quality: QualityEvaluator(rules: rules, languageResolver: languages).evaluate(artifact),
            deadCode: DeadCodeScan(artifact: artifact, languages: languages, index: index).report,
            health: HealthCheck(artifact: artifact).report
        ).findings
    }
}
