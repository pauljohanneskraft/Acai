import Testing
@testable import AcaiCore

@Suite("Core: ambiguous-name diagnostics")
struct AmbiguityDiagnosticTests {

    private func type(
        _ id: String, _ name: String, file: String, line: Int, inherits: [String] = []
    ) -> TypeDeclaration {
        var declaration = TypeDeclaration(
            id: id, name: name, qualifiedName: id, kind: .class, accessLevel: .public,
            location: SourceLocation(filePath: file, line: line, column: 1))
        declaration.inheritedTypes = inherits.map { TypeReference(name: $0) }
        return declaration
    }

    /// Two declarations of `Order`, so every reference to the simple name is ambiguous.
    private func artifact(relationships: [Relationship], extraTypes: [TypeDeclaration] = []) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [
                type("Billing.Order", "Order", file: "Billing/Order.swift", line: 1),
                type("Shipping.Order", "Order", file: "Shipping/Order.swift", line: 1)
            ] + extraTypes,
            relationships: relationships)
    }

    @Test("One ambiguous name referenced 50 times in one file is one diagnostic, and parse trust stays 1.0")
    func fiftyReferencesToOneAmbiguousNameInOneFileYieldOneDiagnostic() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let edges = (0..<50).map { index in
            Relationship(
                kind: .dependency, source: "Catalog", target: "Order",
                label: "use\(index)", origin: "Catalog.swift")
        }
        let enriched = artifact(relationships: edges, extraTypes: [catalog])
            .enriched(configuration: .test)
        let report = HealthCheck(artifact: enriched).report

        #expect(report.resolutionDiagnostics.count == 1)
        #expect(report.score == 1)
        #expect(report.resolutionDiagnostics.first?.message.contains("'Order'") == true)
    }

    /// The same name in two files is two findings: the fix is per file, so each needs its own target.
    @Test func theSameAmbiguousNameInTwoFilesIsReportedOncePerFile() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let invoice = type("Invoice", "Invoice", file: "Invoice.swift", line: 7)
        let edges = ["Catalog", "Invoice"].flatMap { source in
            (0..<5).map { index in
                Relationship(
                    kind: .dependency, source: source, target: "Order",
                    label: "use\(index)", origin: "\(source).swift")
            }
        }
        let enriched = artifact(relationships: edges, extraTypes: [catalog, invoice])
            .enriched(configuration: .test)
        let paths = HealthCheck(artifact: enriched).report.resolutionDiagnostics.map(\.location.filePath)

        #expect(paths.sorted() == ["Catalog.swift", "Invoice.swift"])
    }

    /// An edge carries no line of its own, so the referencing type's declaration supplies one. The
    /// old reading took `origin` and line 0, which is what made 85 of this repo's diagnostics
    /// unjumpable.
    @Test func anEndpointIsReportedAtTheReferencingDeclarationsOwnLine() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let enriched = artifact(
            relationships: [
                Relationship(kind: .dependency, source: "Catalog", target: "Order", origin: "Catalog.swift")
            ],
            extraTypes: [catalog]
        ).enriched(configuration: .test)
        let diagnostic = HealthCheck(artifact: enriched).report.resolutionDiagnostics.first

        #expect(diagnostic?.location.filePath == "Catalog.swift")
        #expect(diagnostic?.location.line == 12)
    }

    /// An inferred edge has no `origin` at all; the referencing declaration still locates it.
    @Test func anEndpointWithoutAnOriginIsStillLocated() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let enriched = artifact(
            relationships: [Relationship(kind: .dependency, source: "Catalog", target: "Order")],
            extraTypes: [catalog]
        ).enriched(configuration: .test)
        let diagnostic = HealthCheck(artifact: enriched).report.resolutionDiagnostics.first

        #expect(diagnostic?.location.filePath == "Catalog.swift")
        #expect(diagnostic?.location.line == 12)
    }

    /// Reported at the subtype's own declaration, not at line 0 of an empty path.
    @Test func anAmbiguousSupertypeIsReportedAtTheSubtypeSite() {
        let shipment = type("Shipment", "Shipment", file: "Shipment.swift", line: 30, inherits: ["Order"])
        let enriched = artifact(relationships: [], extraTypes: [shipment])
            .enriched(configuration: .test)
        let diagnostic = HealthCheck(artifact: enriched).report.resolutionDiagnostics.first

        #expect(diagnostic?.location.filePath == "Shipment.swift")
        #expect(diagnostic?.location.line == 30)
    }

    @Test("Re-running enrichment neither duplicates nor drops an ambiguity diagnostic")
    func enrichmentStaysIdempotentOverAmbiguity() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let once = artifact(
            relationships: [
                Relationship(kind: .dependency, source: "Catalog", target: "Order", origin: "Catalog.swift")
            ],
            extraTypes: [catalog]
        ).enriched(configuration: .test)

        #expect(once.metadata.parseDiagnostics.count == 1)
        #expect(once.enriched(configuration: .test).metadata.parseDiagnostics == once.metadata.parseDiagnostics)
    }

    @Test func noDiagnosticCarriesAnEmptyFilePath() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let shipment = type("Shipment", "Shipment", file: "Shipment.swift", line: 3, inherits: ["Order"])
        let enriched = artifact(
            relationships: [
                Relationship(kind: .dependency, source: "Catalog", target: "Order", origin: "Catalog.swift")
            ],
            extraTypes: [catalog, shipment]
        ).enriched(configuration: .test)

        #expect(!enriched.metadata.parseDiagnostics.isEmpty)
        #expect(enriched.metadata.parseDiagnostics.allSatisfy { !$0.location.filePath.isEmpty })
    }
}
