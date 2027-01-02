import Testing
@testable import AcaiCore
@testable import AcaiDiagram

@Suite("Shared artifact index")
struct SharedArtifactIndexTests {

    private func artifact() -> CodeArtifact {
        let service = TypeDeclaration(
            id: "Service", name: "Service", qualifiedName: "Service", kind: .class, accessLevel: .internal,
            members: [
                Member(name: "load", kind: .method, accessLevel: .internal),
                Member(name: "unused", kind: .method, accessLevel: .internal)
            ])
        let inner = TypeDeclaration(
            id: "Client.Inner", name: "Inner", qualifiedName: "Client.Inner", kind: .class, accessLevel: .internal,
            inheritedTypes: [TypeReference(name: "Service")])
        let client = TypeDeclaration(
            id: "Client", name: "Client", qualifiedName: "Client", kind: .class, accessLevel: .internal,
            inheritedTypes: [TypeReference(name: "Inner")],
            members: [Member(
                name: "run", kind: .method, accessLevel: .internal,
                callSites: [CallSite(receiver: .type("Service"), methodName: "load")])],
            nestedTypes: [inner])
        return CodeArtifact(metadata: .init(sourceLanguage: .swift), types: [client, service],
            relationships: [Relationship(kind: .inheritance, source: "Client", target: "Inner")])
    }

    private let languages = LanguageConfigurationResolver(single: .test)

    /// One pass indexes extension targets; the other is the single ``ArtifactIndex``.
    @Test func enrichmentMetricsAndCallGraphBuildOneIndex() {
        let counter = TypeFlattenCounter()
        let (enriched, index) = artifact().enrichedAndIndexed(using: languages, counting: counter)

        #expect(enriched.computeMetrics(index: index) == enriched.computeMetrics())
        #expect(CallGraphBuilder().build(from: enriched, index: index) == CallGraphBuilder().build(from: enriched))
        #expect(counter.count == 2)
    }

    @Test func theIndexDescribesTheEnrichedTypes() {
        let (enriched, index) = artifact().enrichedAndIndexed(using: languages, counting: nil)

        #expect(index.types == enriched.flattened())
        #expect(index.type(id: "Client")?.inheritedTypes.map(\.name) == ["Client.Inner"])
    }

    @Test func theFirstOfSeveralTypesSharingAnIDIsLookedUp() {
        let types = [TypeKind.class, .struct].map {
            TypeDeclaration(id: "Twin", name: "Twin", qualifiedName: "Twin", kind: $0, accessLevel: .internal)
        }

        #expect(ArtifactIndex(types: types).type(id: "Twin")?.kind == .class)
    }

    /// The artifact's own types are gone, so an analysis that indexed them again would find nothing.
    @Test func downstreamAnalysesReadTheIndexTheyAreGiven() {
        var (enriched, index) = artifact().enrichedAndIndexed(using: languages, counting: nil)
        enriched.types = []

        #expect(enriched.computeMetrics(index: index).types.map(\.id) == ["Client", "Client.Inner", "Service"])
        #expect(CallGraphBuilder().build(from: enriched, index: index).edges.count == 1)
        #expect(DeadCodeScan(artifact: enriched, languages: languages, index: index).report.candidates.map(\.id)
            == ["Client.run()", "Service.unused()"])
        #expect(FocusedSubsetBuilder(
            types: enriched.types, relationships: enriched.relationships,
            configuration: FocusConfiguration(rootTypeName: "Client"),
            modules: ModuleMap(artifact: enriched), index: index
        ).subset.relationships.isEmpty == false)
    }
}
