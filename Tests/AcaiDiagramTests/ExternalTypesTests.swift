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

    @Test(arguments: [("Core", ["Core.Widget", "App.Screen"]), ("Foundation", ["Core.Widget"])])
    func aFocusedDiagramReachesAnotherModulesTypeThroughAnImport(imported: String, drawn: [String]) {
        func type(_ name: String, in module: String) -> TypeDeclaration {
            TypeDeclaration(
                id: "\(module).\(name)", name: name, qualifiedName: "\(module).\(name)", kind: .class,
                accessLevel: .public, location: .init(filePath: "Sources/\(module)/\(name).swift", line: 1, column: 1))
        }
        let artifact = CodeArtifact(
            metadata: .init(
                sourceLanguage: .swift, imports: ["Sources/App/Screen.swift": [.init(module: imported)]]),
            types: [type("Widget", in: "Core"), type("Screen", in: "App")],
            relationships: [Relationship(kind: .inheritance, source: "App.Screen", target: "Widget")])
        let focus = FocusConfiguration(rootTypeName: "Core.Widget", direction: .dependents)
        let options = EnrichmentOptions(focus: focus, languages: .init(single: .test))

        #expect(ClassDiagram(artifact: artifact, options: options).types.map(\.id) == drawn)
    }
}
