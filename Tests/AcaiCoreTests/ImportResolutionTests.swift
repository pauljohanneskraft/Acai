import Testing
@testable import AcaiCore

@Suite("Core: Import-aware name resolution")
struct ImportResolutionTests {
    private let screenPath = "Sources/App/Screen.swift"

    private func type(
        _ name: String, in filePath: String, inheriting supertype: String? = nil, properties: [Member] = [],
        extending target: String? = nil
    ) -> TypeDeclaration {
        TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: target == nil ? .class : .extension, accessLevel: .public,
            inheritedTypes: supertype.map { [TypeReference(name: $0)] } ?? [], members: properties,
            extensionOf: target,
            location: SourceLocation(filePath: filePath, line: 1, column: 1))
    }

    private func property(_ name: String, type: String, in filePath: String) -> Member {
        Member(
            name: name, kind: .property, accessLevel: .public, type: TypeReference(name: type),
            location: SourceLocation(filePath: filePath, line: 2, column: 1))
    }

    private func enriched(
        _ types: [TypeDeclaration], imports: [String: [String]], roots: [String] = ["."], sourceDirs: [String] = []
    ) -> CodeArtifact {
        let artifact = CodeArtifact(
            metadata: .init(
                sourceLanguage: .swift, filePaths: types.compactMap { $0.location?.filePath },
                discoveredRoots: roots.map {
                    .init(path: $0, detector: "Test", languages: [.swift], sourceDirs: sourceDirs)
                },
                imports: imports.mapValues { $0.map(CodeArtifact.Import.init(module:)) }),
            types: types)
        return artifact.scopingTypeIDs(modules: ModuleMap(artifact: artifact)).enriched()
    }

    /// `App.Screen` inherits from and holds a `Widget`, which `Core` and `Kit` both declare.
    private func screenFixture(imports: [String: [String]]) -> CodeArtifact {
        enriched(
            [
                type("Widget", in: "Sources/Core/Widget.swift"),
                type("Widget", in: "Sources/Kit/Widget.swift"),
                type(
                    "Screen", in: screenPath, inheriting: "Widget",
                    properties: [property("widget", type: "Widget", in: screenPath)])
            ],
            imports: imports)
    }

    private func supertype(of id: String, in artifact: CodeArtifact) -> String? {
        artifact.types.first { $0.id == id }?.inheritedTypes.first?.name
    }

    private func targets(from id: String, in artifact: CodeArtifact) -> Set<String> {
        Set(artifact.relationships.filter { $0.source == id }.map(\.target))
    }

    @Test(arguments: ["Core", "Kit"])
    func aNameResolvesToTheImportedModulesType(module: String) {
        let artifact = screenFixture(imports: [screenPath: [module, "Foundation"]])

        #expect(supertype(of: "App.Screen", in: artifact) == "\(module).Widget")
        #expect(targets(from: "App.Screen", in: artifact) == ["\(module).Widget"])
        #expect(artifact.metadata.parseDiagnostics.isEmpty)
    }

    @Test(arguments: [[], ["Foundation"]])
    func aNameNoImportedModuleDeclaresStaysUnresolved(imports: [String]) {
        let artifact = enriched(
            [
                type("Widget", in: "Sources/Core/Widget.swift"),
                type(
                    "Screen", in: screenPath, inheriting: "Widget",
                    properties: [property("widget", type: "Widget", in: screenPath)])
            ],
            imports: [screenPath: imports])

        #expect(supertype(of: "App.Screen", in: artifact) == "Widget")
        #expect(targets(from: "App.Screen", in: artifact) == ["Widget"])
        #expect(artifact.metadata.parseDiagnostics.isEmpty)
    }

    @Test func aNameTwoImportedModulesDeclareIsAmbiguous() {
        let artifact = screenFixture(imports: [screenPath: ["Core", "Kit"]])

        #expect(supertype(of: "App.Screen", in: artifact) == "Widget")
        #expect(targets(from: "App.Screen", in: artifact) == ["Widget"])
        #expect(artifact.metadata.parseDiagnostics.map(\.location.filePath) == [screenPath])
    }

    @Test func aFileWithoutImportDataMayNameEveryModulesTypes() {
        let widget = type("Widget", in: "Sources/Core/Widget.swift")
        let screen = type("Screen", in: screenPath, inheriting: "Widget")
        let otherFile = ["Sources/Core/Widget.swift": ["Foundation"]]

        #expect(supertype(of: "App.Screen", in: enriched([widget, screen], imports: otherFile)) == "Core.Widget")
        #expect(screenFixture(imports: otherFile).metadata.parseDiagnostics.count == 1)
    }

    @Test func aModulesOwnTypesNeedNoImport() {
        let artifact = enriched(
            [
                type("Widget", in: "Sources/App/Widget.swift"),
                type("Widget", in: "Sources/Core/Widget.swift"),
                type("Screen", in: screenPath, inheriting: "Widget")
            ],
            imports: [screenPath: ["Core"]])

        #expect(supertype(of: "App.Screen", in: artifact) == "App.Widget")
    }

    @Test func foldersOfOneSourceDirectoryNeedNoImport() {
        let artifact = enriched(
            [
                type("Widget", in: "Shop/Views/src/Widget.swift"),
                type("Screen", in: "Shop/Screens/src/Screen.swift", inheriting: "Widget")
            ],
            imports: ["Shop/Screens/src/Screen.swift": []], sourceDirs: ["Shop"])

        #expect(supertype(of: "Screens.Screen", in: artifact) == "Views.Widget")
    }

    @Test func theFileAMemberIsWrittenInDecidesWhatItImports() {
        let extensionPath = "Sources/App/Screen+Widget.swift"
        let artifact = enriched(
            [
                type("Widget", in: "Sources/Core/Widget.swift"),
                type(
                    "Screen", in: screenPath,
                    properties: [property("widget", type: "Widget", in: extensionPath)])
            ],
            imports: [screenPath: [], extensionPath: ["Core"]])

        #expect(targets(from: "App.Screen", in: artifact) == ["Core.Widget"])
    }

    /// Both projects have a `Core` with a `Widget`; only `web` has a `Net` with a `Client`.
    @Test func anImportMeansTheImportingProjectsModuleBeforeAnothers() {
        let paths = ["ios/Sources/App/Screen.swift", "ios/Sources/App/Page.swift"]
        let artifact = enriched(
            [
                type("Widget", in: "ios/Sources/Core/Widget.swift"),
                type("Widget", in: "web/Sources/Core/Widget.swift"),
                type("Gadget", in: "web/Sources/Core/Gadget.swift"),
                type("Client", in: "web/Sources/Net/Client.swift"),
                type("Screen", in: paths[0], inheriting: "Widget", properties: [
                    property("gadget", type: "Gadget", in: paths[0])
                ]),
                type("Page", in: paths[1], inheriting: "Client")
            ],
            imports: [paths[0]: ["Core"], paths[1]: ["Net"]], roots: ["ios", "web"])

        #expect(supertype(of: "ios/App.Screen", in: artifact) == "ios/Core.Widget")
        #expect(targets(from: "ios/App.Screen", in: artifact) == ["Gadget"])
        #expect(supertype(of: "ios/App.Page", in: artifact) == "web/Net.Client")
    }

    @Test(arguments: [(["Core"], ["Core"]), (["Kit"], ["Kit"]), (["Core", "Kit"], []), (["Foundation"], [])])
    func anExtensionExtendsTheImportedModulesType(imports: [String], extended: [String]) {
        let artifact = enriched(
            [
                type("Widget", in: "Sources/Core/Widget.swift"),
                type("Widget", in: "Sources/Kit/Widget.swift"),
                type(
                    "Widget", in: screenPath, inheriting: "Loud",
                    properties: [property("volume", type: "Int", in: screenPath)], extending: "Widget")
            ],
            imports: [screenPath: imports])

        #expect(artifact.types.filter { !$0.members.isEmpty }.map(\.id) == extended.map { "\($0).Widget" })
        #expect(artifact.relationships.map(\.source) == extended.map { "\($0).Widget" })
    }

    @Test(arguments: [(["Core"], ["App.Screen"]), (["Foundation"], [])])
    func onlyAnImportingTypeDependsOnAnotherModulesType(imports: [String], dependents: [String]) {
        let artifact = enriched(
            [
                type("Widget", in: "Sources/Core/Widget.swift"),
                type("Screen", in: screenPath, properties: [property("widget", type: "Widget", in: screenPath)])
            ],
            imports: [screenPath: imports])

        #expect(ImpactAnalysis(artifact: artifact, rootType: "Core.Widget").report.dependents.map(\.id) == dependents)
    }

    @Test func mergingKeepsEveryFilesImportsOnce() {
        func part(_ imports: [String: [String]]) -> CodeArtifact {
            CodeArtifact(metadata: .init(
                sourceLanguage: .swift, imports: imports.mapValues { $0.map(CodeArtifact.Import.init(module:)) }))
        }
        let merged = CodeArtifact(merging: [
            part(["A.swift": ["Core"], "B.swift": []]), part(["A.swift": ["Core", "Kit"], "C.swift": ["Net"]])
        ])

        #expect(merged?.metadata.imports == part(
            ["A.swift": ["Core", "Kit"], "B.swift": [], "C.swift": ["Net"]]).metadata.imports)
    }
}
