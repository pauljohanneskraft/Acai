import Foundation
import Testing
import AcaiArtifactGenerator
import AcaiCore
@testable import AcaiLibrary

/// Properties that must hold for *every* valid artifact, checked over seeded random ones rather than
/// the handful of shapes a hand-written fixture covers. A failure reports its seed; replay it with
/// `ArtifactGenerator(seed:)`.
@Suite("Artifact invariants", .timeLimit(.minutes(1)))
struct ArtifactInvariantTests {
    /// A real language's classification, not a test fixture: enrichment's primitive/collection
    /// handling is what makes a second pass a candidate for adding edges the first already added.
    private let configuration = SwiftCodeParser().configuration

    @Test("Enrichment is idempotent")
    func enrichmentIsIdempotent() {
        for seed in ArtifactInvariantSeeds.standard.seeds {
            let artifact = ArtifactGenerator(seed: seed).makeArtifact()
            let once = artifact.enriched(configuration: configuration)
            let twice = once.enriched(configuration: configuration)
            #expect(once == twice, "enrichment is not idempotent for seed \(seed)")
        }
    }

    @Test("Call-site receiver resolution is idempotent")
    func callSiteResolutionIsIdempotent() {
        for seed in ArtifactInvariantSeeds.standard.seeds {
            let artifact = ArtifactGenerator(seed: seed).makeArtifact()
                .enriched(configuration: configuration)
            let once = artifact.resolvingCallSiteReceivers()
            #expect(once == once.resolvingCallSiteReceivers(), "not idempotent for seed \(seed)")
        }
    }

    @Test("Encoding and decoding an artifact is the identity")
    func codingIsIdentity() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for seed in ArtifactInvariantSeeds.standard.seeds {
            let artifact = ArtifactGenerator(seed: seed).makeArtifact()
            for candidate in [artifact, artifact.enriched(configuration: configuration)] {
                let decoded = try JSONDecoder().decode(
                    CodeArtifact.self, from: try encoder.encode(candidate))
                #expect(decoded == candidate, "coding is not the identity for seed \(seed)")
            }
        }
    }

    /// Every name the generated types leave external is declared by two other modules, so it becomes ambiguous.
    @Test("An ambiguous reference is diagnosed once, on the first pass", arguments: [UInt64(1), 190])
    func ambiguousReferencesAreDiagnosedOnceOnTheFirstPass(seed: UInt64) {
        let artifact = ArtifactGenerator(seed: seed).makeArtifact()
            .declaringExternalNamesTwice(configuration: configuration)
        let once = artifact.enriched(configuration: configuration)
        let ambiguous = once.metadata.parseDiagnostics.filter { $0.kind == .unresolvedReference }
        #expect(!ambiguous.isEmpty, "seed \(seed) no longer produces an ambiguous reference")
        #expect(once.metadata.parseDiagnostics == once.enriched(configuration: configuration)
            .metadata.parseDiagnostics)
    }

    @Test("Every diagnostic the generated corpus produces carries a file path")
    func everyDiagnosticCarriesAFilePath() {
        for seed in ArtifactInvariantSeeds.standard.seeds {
            let enriched = ArtifactGenerator(seed: seed).makeArtifact()
                .enriched(configuration: configuration)
            for diagnostic in enriched.metadata.parseDiagnostics {
                #expect(
                    !diagnostic.location.filePath.isEmpty,
                    "seed \(seed) produced a \(diagnostic.kind.rawValue) diagnostic with no file path")
            }
        }
    }

    @Test("Flattening keeps every type exactly once, under a unique id")
    func flatteningPreservesEveryTypeUnderAUniqueID() {
        for seed in ArtifactInvariantSeeds.standard.seeds {
            let artifact = ArtifactGenerator(seed: seed).makeArtifact()
            let flattened = artifact.flattened()
            #expect(
                flattened.count == Set(flattened.map(\.id)).count,
                "flattening produced a duplicate id for seed \(seed)"
            )
            #expect(
                flattened.count == artifact.declaredTypeCount,
                "flattening lost or duplicated a type for seed \(seed)"
            )
        }
    }
}

private extension CodeArtifact {
    func declaringExternalNamesTwice(configuration: LanguageConfiguration) -> CodeArtifact {
        let enriched = enriched(configuration: configuration)
        let declaredIDs = Set(enriched.flattened().map(\.id))
        let externalNames = Set(enriched.relationships.map(\.target)).subtracting(declaredIDs).sorted()
        var copy = self
        copy.types += ["First", "Second"].flatMap { module in
            externalNames.map { name in
                TypeDeclaration(
                    id: "\(module).\(name)", name: name, qualifiedName: "\(module).\(name)", kind: .class,
                    accessLevel: .public,
                    location: SourceLocation(filePath: "Sources/\(module)/\(name).swift", line: 1, column: 1))
            }
        }
        return copy
    }

    /// Every declaration in the tree, counted without going through `flattened()` — the thing under
    /// test cannot also be the expectation.
    var declaredTypeCount: Int {
        func count(_ types: [TypeDeclaration]) -> Int {
            types.reduce(0) { $0 + 1 + count($1.nestedTypes) }
        }
        return count(types)
    }
}
