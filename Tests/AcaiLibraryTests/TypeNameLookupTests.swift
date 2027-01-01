import Foundation
import Testing
@testable import AcaiLibrary

@Suite("Type name lookup")
struct TypeNameLookupTests {
    private func analyze(_ files: [String: String]) async throws -> CodeArtifact {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("acai-name-lookup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, source) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try source.write(to: url, atomically: true, encoding: .utf8)
        }
        return try await AnalysisService.standard.analyzeProject(at: root, allowedLanguages: [])
    }

    private func targets(of source: String, in artifact: CodeArtifact) -> Set<String> {
        Set(artifact.relationships.filter { $0.source == source }.map(\.target))
    }

    private let externalName = [
        "Sources/Git/Clone.swift": """
            struct Clone { var repository: Repository; func open() { _ = Repository(path: "") } }
            """,
        "Sources/App/Client.swift": "public struct Client { public struct Repository {} }"
    ]

    @Test("An external name stays unresolved beside another module's nested type of that name")
    func externalNameIsNotAForeignNestedType() async throws {
        let artifact = try await analyze(externalName)
        #expect(targets(of: "Git.Clone", in: artifact) == ["Repository"])
        #expect(artifact.metadata.parseDiagnostics.isEmpty)

        let metrics = artifact.computeMetrics()
        #expect(metrics.modules.map(\.efferentCoupling) == [0, 0])
        #expect(metrics.types.map(\.fanIn) == [0, 0, 0])
    }

    @Test("The class diagram and its focus draw such a name as external")
    func diagramsKeepAnExternalName() async throws {
        let artifact = try await analyze(externalName)
        for focus in [nil, FocusConfiguration(rootTypeName: "Clone")] {
            let diagram = ClassDiagramBuilder(options: ClassDiagramOptions(
                showExternalTypes: true, focus: focus, languages: artifact.standardLanguageResolver)
            ).build(from: artifact)
            #expect(diagram.relationships.filter { $0.source == "Git.Clone" }.map(\.target) == ["Repository"])
            #expect(diagram.types.count == (focus == nil ? 3 : 1))
        }
        let report = ImpactAnalysis(artifact: artifact, rootType: "Client.Repository").report
        #expect(report.found)
        #expect(report.dependents.isEmpty)
    }

    @Test("A foreign nested protocol of an external supertype's name exempts nothing from the dead-code scan")
    func externalSupertypeOwesNoRequirements() async throws {
        let artifact = try await analyze([
            "Sources/Git/Clone.swift": "struct Clone: Repository { func open() {} }",
            "Sources/App/Client.swift": "public struct Client { public protocol Repository { func open() } }"
        ])
        let report = DeadCodeScan(artifact: artifact, languages: artifact.standardLanguageResolver).report
        #expect(report.candidates.map(\.id) == ["Clone.open()"])
    }

    @Test("A type names its own nested type, and a nested type its siblings")
    func enclosingTypesComeFirst() async throws {
        let artifact = try await analyze([
            "Sources/App/Operation.swift": """
                struct Operation {
                    enum Kind {}
                    struct Step { var kind: Kind }
                    var kind: Kind
                    func make() { _ = Kind.self }
                }
                """,
            "Sources/App/Other.swift": "struct Other { enum Kind {}; var kind: Kind }",
            "Sources/App/Kind.swift": "enum Kind {}",
            "Sources/App/User.swift": "struct User { var kind: Kind }"
        ])
        #expect(targets(of: "App.Operation", in: artifact) == ["App.Operation.Kind"])
        #expect(targets(of: "App.Operation.Step", in: artifact) == ["App.Operation.Kind"])
        #expect(targets(of: "App.Other", in: artifact) == ["App.Other.Kind"])
        #expect(targets(of: "App.User", in: artifact) == ["App.Kind"])
    }

    @Test("A nested type hides the type around it that has the same name")
    func aNestedTypeHidesItsNamesake() async throws {
        let artifact = try await analyze([
            "Sources/App/Node.swift": "struct Node { enum Node {}; var child: Node }"
        ])
        #expect(targets(of: "App.Node", in: artifact) == ["App.Node.Node"])
    }

    @Test("A supertype is looked up outside the type's own body")
    func supertypesIgnoreOwnNestedTypes() async throws {
        let artifact = try await analyze([
            "Sources/App/Node.swift": """
                protocol Element {}
                struct Node: Element { struct Element {} }
                """
        ])
        #expect(targets(of: "App.Node", in: artifact) == ["App.Element"])
        #expect(artifact.types.first { $0.id == "App.Node" }?.inheritedTypes.map(\.name) == ["App.Element"])
    }

    @Test("A file's own private type wins over a namesake in its module")
    func sameFileComesBeforeSameModule() async throws {
        let artifact = try await analyze([
            "Sources/App/A.swift": "private struct Helper {}\nstruct First { private var helper: Helper }",
            "Sources/App/B.swift": "struct Helper {}\nstruct Second { var helper: Helper }"
        ])
        #expect(targets(of: "App.First", in: artifact) == ["Sources/App/A.swift:Helper"])
        #expect(targets(of: "App.Second", in: artifact) == ["App.Helper"])
    }

    @Test("Another module's type is found only when it is visible there", arguments: [
        ("struct Shape {}", "Shape"),
        ("public struct Shape {}", "Core.Shape"),
        ("package struct Shape {}", "Core.Shape")
    ])
    func visibilityAcrossModules(declaration: String, target: String) async throws {
        let artifact = try await analyze([
            "Sources/Core/Shape.swift": declaration,
            "Sources/Other/Shape.swift": "struct Shape {}",
            "Sources/App/Canvas.swift": "struct Canvas { var shape: Shape }"
        ])
        #expect(targets(of: "App.Canvas", in: artifact) == [target])
        #expect(artifact.metadata.parseDiagnostics.isEmpty)
    }

    @Test("A type nested in an internal one is as invisible to other modules, even spelled in full")
    func nestedTypesAreNoMoreVisibleThanTheirOwner() async throws {
        let artifact = try await analyze([
            "Sources/Core/Outer.swift": """
                struct Outer { public struct Inner {} }
                public struct Open { public struct Inner {} }
                """,
            "Sources/App/User.swift": "struct User { var hidden: Outer.Inner; var shown: Open.Inner }"
        ])
        #expect(targets(of: "App.User", in: artifact) == ["Outer.Inner", "Core.Open.Inner"])
    }

    @Test("The same module wins over a public namesake elsewhere, also in metrics")
    func sameModuleWins() async throws {
        let artifact = try await analyze([
            "Sources/Core/Shape.swift": "public struct Shape {}",
            "Sources/App/Shape.swift": "struct Shape {}",
            "Sources/App/Canvas.swift": "struct Canvas { func draw() { _ = Shape() } }"
        ])
        let metrics = artifact.computeMetrics()
        #expect(metrics.types.filter { $0.fanIn == 1 }.map(\.id) == ["App.Shape"])
        #expect(metrics.types.filter { $0.featureEnvyMethods == 1 }.map(\.id) == ["App.Canvas"])
        #expect(metrics.modules.map(\.efferentCoupling) == [0, 0])
    }

    @Test("What an extension's body names is measured in the extension's module")
    func extensionBodiesAreMeasuredInTheirOwnModule() async throws {
        let artifact = try await analyze([
            "Sources/Core/Host.swift": "public struct Host {}\nstruct Shape {}",
            "Sources/Feature/Host+Draw.swift": """
                struct Shape {}
                struct Pen {}
                extension Host {
                    func draw() { _ = Shape() }
                    func write() { _ = Pen() }
                }
                """
        ])
        let metrics = artifact.computeMetrics()
        #expect(metrics.types.filter { $0.fanIn == 1 }.map(\.id) == ["Feature.Shape", "Feature.Pen"])
        #expect(metrics.modules.map(\.efferentCoupling) == [0, 0])
        #expect(metrics.types.filter { $0.featureEnvyMethods == 2 }.map(\.id) == ["Core.Host"])
    }

    @Test("Folders without a module layout may be one module, so internal types stay visible between them")
    func guessedModulesShareInternalTypes() async throws {
        let artifact = try await analyze([
            "App/Screen.swift": "struct Screen { var theme: Theme }",
            "Shared/Theme.swift": "struct Theme {}"
        ])
        #expect(targets(of: "App.Screen", in: artifact) == ["Shared.Theme"])
    }

    @Test("Folders inside one declared source directory may be one module", arguments: [
        ("Package.swift", #"let package = Package(name: "App", targets: [.target(name: "App", path: "Sources")])"#,
         "Models.User"),
        ("App.xcodeproj/project.pbxproj", "", "Models.User"),
        ("Package.swift",
         #"let package = Package(name: "App", targets: [.target(name: "Models"), .target(name: "Views")])"#,
         "User")
    ])
    func aDeclaredSourceDirectoryIsNotSplitByItsFolders(
        path: String, manifest: String, target: String
    ) async throws {
        let artifact = try await analyze([
            path: manifest,
            "Sources/Models/User.swift": "struct User {}",
            "Sources/Views/Profile.swift": "struct Profile { var user: User }"
        ])
        #expect(targets(of: "Views.Profile", in: artifact) == [target])
    }

    @Test("A private type of another file is still found when nothing else has its name")
    func modulePrivateNamesResolve() async throws {
        let artifact = try await analyze([
            "lib/base.dart": "part 'user.dart';\nclass _Base {}\n",
            "lib/user.dart": "part of 'base.dart';\nclass User extends _Base {}\n"
        ])
        #expect(artifact.relationships.map(\.target) == ["lib/base.dart:_Base"])
    }

    @Test("A subclass in another module names a protected type its superclass declares")
    func protectedNestedTypesAreInherited() async throws {
        let artifact = try await analyze([
            "core/src/main/java/Base.java": "public class Base { protected static class Slot {} }",
            "app/src/main/java/Sub.java": "public class Sub extends Base { Slot slot; }"
        ])
        #expect(targets(of: "app.Sub", in: artifact) == ["core.Base", "core.Base.Slot"])
    }

    @Test("An extension's conformance names the protocol of the extension's module")
    func extensionConformanceResolvesInItsOwnModule() async throws {
        let artifact = try await analyze([
            "Sources/Core/Thing.swift": "public protocol Shape {}\npublic struct Thing: Shape {}",
            "Sources/Feature/Thing+Shape.swift": "protocol Shape {}\nextension Thing: Shape {}"
        ])
        #expect(targets(of: "Core.Thing", in: artifact) == ["Core.Shape", "Feature.Shape"])
        #expect(artifact.types.first { $0.id == "Core.Thing" }?.inheritedTypes.map(\.name)
            == ["Core.Shape", "Feature.Shape"])
    }

    @Test("A type is not mistaken for one whose path starts with its module's name")
    func aModuleIsNotATypeOfThatName() async throws {
        let artifact = try await analyze([
            "Sources/Core/Host.swift": "public enum Feature { public struct Widget {} }\npublic struct Host {}",
            "Sources/Feature/Widget.swift": "struct Widget {}\nextension Host { func use(_ widget: Widget) {} }"
        ])
        #expect(targets(of: "Core.Host", in: artifact) == ["Feature.Widget"])
        let again = artifact.enriched(using: artifact.standardLanguageResolver)
        #expect(targets(of: "Core.Host", in: again) == ["Feature.Widget"])
    }

    @Test("A nested type's supertype is looked up in the types around it first", arguments: [
        ("Sources/App/Node.swift", "protocol Element {}\nstruct Node { protocol Element {}; struct Leaf: Element {} }"),
        ("app/src/main/kotlin/Node.kt", "interface Element\nclass Node { interface Element\nclass Leaf : Element }"),
        ("app/src/main/java/Node.java",
         "interface Element {}\nclass Node { interface Element {} static class Leaf implements Element {} }")
    ])
    func nestedSupertypesComeFirst(path: String, source: String) async throws {
        let artifact = try await analyze([path: source])
        let leaf = try #require(artifact.flattened().first { $0.name == "Leaf" })
        let element = try #require(artifact.flattened().first { $0.id.hasSuffix(".Node.Element") })
        #expect(targets(of: leaf.id, in: artifact) == [element.id])
        #expect(leaf.inheritedTypes.map(\.name) == [element.id])
    }

    @Test("A supertype can be one the enclosing type inherits, whichever file declares it")
    func supertypesThroughTheEnclosingTypesSuperclass() async throws {
        let artifact = try await analyze([
            "app/src/main/kotlin/A.kt": "class Sub : Marker, Middle() { class Part : Slot() }",
            "app/src/main/kotlin/B.kt": "interface Marker\nopen class Middle : Root()",
            "app/src/main/kotlin/C.kt": "open class Root { open class Slot }",
            "app/src/main/kotlin/D.kt": "open class Slot"
        ])
        #expect(targets(of: "app.Sub.Part", in: artifact) == ["app.Root.Slot"])
        #expect(artifact.flattened().first { $0.id == "app.Sub.Part" }?.inheritedTypes.map(\.name)
            == ["app.Root.Slot"])
    }

    @Test("An extension's external supertype is not a hidden namesake in the extended type's module")
    func extensionSupertypeStaysExternal() async throws {
        let artifact = try await analyze([
            "Sources/Core/Thing.swift": "protocol Shape { func area() }\npublic struct Thing {}",
            "Sources/Feature/Thing+Shape.swift": "extension Thing: Shape { func area() {} }"
        ])
        let languages = artifact.standardLanguageResolver
        for enriched in [artifact, artifact.enriched(using: languages)] {
            #expect(enriched.types.first { $0.id == "Core.Thing" }?.inheritedTypes.map(\.name) == ["Shape"])
            #expect(targets(of: "Core.Thing", in: enriched) == ["Shape"])
        }
        #expect(DeadCodeScan(artifact: artifact, languages: languages).report.candidates.map(\.id) == ["Thing.area()"])
        #expect(ImpactAnalysis(artifact: artifact, rootType: "Core.Shape").report.dependents.isEmpty)
    }

    @Test("A parser doesn't settle for another type's nested type before the module is known")
    func aTopLevelTypeInAnotherFileWinsOverAnUnrelatedNestedOne() async throws {
        let artifact = try await analyze([
            "app/src/main/kotlin/Canvas.kt": "class Other { open class Shape }\nclass Canvas : Shape()",
            "app/src/main/kotlin/Shape.kt": "open class Shape"
        ])
        #expect(targets(of: "app.Canvas", in: artifact) == ["app.Shape"])
    }

    @Test("Among types a bare name can't mean, the one in the same file is the closest")
    func anUnqualifiedNestedNamePrefersItsOwnFile() async throws {
        let artifact = try await analyze([
            "app/src/main/kotlin/Tree.kt": "class Tree { interface Listener }\nclass Leaf : Tree.Listener",
            "app/src/main/kotlin/Button.kt": "class Button { interface Listener }"
        ])
        #expect(targets(of: "app.Leaf", in: artifact) == ["app.Tree.Listener"])
    }

    @Test("A type in a namespace that has no location is found by its path")
    func namespacedTypesResolve() async throws {
        let artifact = try await analyze([
            "packages/app/src/a.ts":
                "export namespace Graph { export class Grid {} }\nclass Mixed extends Graph.Grid {}"
        ])
        let grid = try #require(artifact.flattened().first { $0.name == "Grid" })
        #expect(targets(of: "app.Mixed", in: artifact) == [grid.id])
        #expect(artifact.types.first { $0.name == "Mixed" }?.inheritedTypes.map(\.name) == [grid.id])
    }

    @Test("A global of a declaration file is found from another package")
    func ambientGlobalsAreVisibleAcrossPackages() async throws {
        let artifact = try await analyze([
            "packages/types/src/global.d.ts": "interface Settings {}",
            "packages/app/src/a.ts": "export class Screen { settings: Settings }"
        ])
        #expect(targets(of: "app.Screen", in: artifact) == ["types.Settings"])
    }
}
