import Foundation
import Testing
import AcaiCore
import AcaiLibrary

@Suite("The equivalence comparison rejects a changed artifact")
struct ContractEquivalenceSelfTests {

    static let perturbations: [any ContractArtifactPerturbation] = [
        ContractDroppedDeclarations(),
        ContractRenamedFirstDeclaration(),
        ContractShiftedLines(),
        ContractShiftedColumns()
    ]

    /// One case per variation kind per language, so no tolerance is checked against Swift alone.
    static let cases: [ContractEquivalencePlan.Case] = {
        var seen: Set<String> = []
        return ContractEquivalenceTests.plan.cases.filter {
            seen.insert("\($0.language.stem)/\($0.variation.kind)").inserted
        }
    }()

    @Test("a perturbed variation result does not match the original", arguments: cases, perturbations)
    func aPerturbedResultIsRejected(
        testCase: ContractEquivalencePlan.Case, perturbation: any ContractArtifactPerturbation
    ) throws {
        let corpus = ContractEquivalenceTests.corpus
        let language = testCase.language
        let original = testCase.variation.original(
            of: try corpus.contractSnippet(feature: testCase.feature, language: language))
        let varied = testCase.variation.varied(original)
        let tolerance = testCase.variation.tolerance
        guard perturbation.isCaught(under: tolerance) else { return }
        let expected = try ContractArtifactProjection(
            union: [
                corpus.artifact(
                    source: original.source, fileName: original.fileName, language: language,
                    parser: original.parser)
            ] + varied.appended,
            tolerance: tolerance)
        let variedArtifact = corpus.artifact(
            source: varied.source, fileName: varied.fileName, language: language, parser: original.parser)
        guard !variedArtifact.types.isEmpty
            || !variedArtifact.freestandingFunctions.isEmpty
            || !variedArtifact.globalVariables.isEmpty else {
            Issue.record("\(testCase) declares nothing, so no perturbation of it can be caught")
            return
        }
        let broken = try ContractArtifactProjection(
            artifact: perturbation.perturbed(variedArtifact), tolerance: tolerance.variedSide)
        #expect(
            broken != expected,
            "\(testCase) still matches the original with \(perturbation.name)")
    }
}
