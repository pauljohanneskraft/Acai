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

    @Test func theSameAmbiguousNameInTwoFilesIsReportedOncePerFileAndCountedOnce() {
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
        let report = HealthCheck(artifact: enriched).report

        #expect(report.resolutionDiagnostics.map(\.location.filePath).sorted() == ["Catalog.swift", "Invoice.swift"])
        #expect(report.ambiguousNameCount == 1)
    }

    @Test func anEdgeIsReportedAtTheLineThatProducedIt() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let enriched = artifact(
            relationships: [
                Relationship(
                    kind: .dependency, source: "Catalog", target: "Order", origin: "Catalog.swift", originLine: 40)
            ],
            extraTypes: [catalog]
        ).enriched(configuration: .test)
        let diagnostic = HealthCheck(artifact: enriched).report.resolutionDiagnostics.first

        #expect(diagnostic?.location.filePath == "Catalog.swift")
        #expect(diagnostic?.location.line == 40)
    }

    @Test func aParsedEdgeWithoutAnOriginIsReportedAtTheReferencingDeclaration() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let enriched = artifact(
            relationships: [Relationship(kind: .dependency, source: "Catalog", target: "Order")],
            extraTypes: [catalog]
        ).enriched(configuration: .test)
        let diagnostic = HealthCheck(artifact: enriched).report.resolutionDiagnostics.first

        #expect(diagnostic?.location.filePath == "Catalog.swift")
        #expect(diagnostic?.location.line == 12)
    }

    @Test func aConformanceDeclaredInAnExtensionIsReportedInTheExtensionsFileOnly() {
        let catalog = type("Catalog", "Catalog", file: "Catalog.swift", line: 12)
        let extensionDeclaration = TypeDeclaration(
            id: "extension.Catalog", name: "Catalog", qualifiedName: "Catalog", kind: .extension,
            accessLevel: .internal, inheritedTypes: [TypeReference(name: "Order")], extensionOf: "Catalog",
            location: SourceLocation(filePath: "Catalog+Order.swift", line: 5, column: 1))
        let enriched = artifact(relationships: [], extraTypes: [catalog, extensionDeclaration])
            .enriched(configuration: .test)
        let locations = HealthCheck(artifact: enriched).report.resolutionDiagnostics
            .map { "\($0.location.filePath):\($0.location.line)" }

        #expect(locations == ["Catalog+Order.swift:5"])
    }

    @Test("A name met as a supertype by one pass and as an inferred property by the next is one diagnostic")
    func aNameReachedByBothEnrichmentPassesIsReportedOnce() {
        let shipment = type("Shipment", "Shipment", file: "Shipping.swift", line: 10, inherits: ["Order"])
        var carrier = type("Carrier", "Carrier", file: "Shipping.swift", line: 40)
        carrier.members = [
            Member(
                name: "order", kind: .property, accessLevel: .internal, type: TypeReference(name: "Order"),
                location: SourceLocation(filePath: "Shipping.swift", line: 44, column: 5))
        ]
        let enriched = artifact(relationships: [], extraTypes: [shipment, carrier]).enriched(configuration: .test)

        #expect(HealthCheck(artifact: enriched).report.resolutionDiagnostics.count == 1)
    }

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
