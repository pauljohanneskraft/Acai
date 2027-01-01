import AcaiCore
import AcaiDiagram
import Testing

@Suite("External types")
struct ExternalTypesTests {
    @Test func aPrimitiveIsNoExternalType() {
        let artifact = CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [TypeDeclaration(id: "A", name: "A", qualifiedName: "A", kind: .enum, accessLevel: .public)],
            relationships: ["Int", "Elsewhere"].map { Relationship(kind: .inheritance, source: "A", target: $0) }
        )
        let options = EnrichmentOptions(showExternalTypes: true, languages: .init(single: .test))
        #expect(ClassDiagram(artifact: artifact, options: options).externalTypes.map(\.id) == ["Elsewhere"])
    }
}
