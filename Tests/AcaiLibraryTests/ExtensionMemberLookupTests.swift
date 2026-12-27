import Foundation
import Testing
import AcaiLibrary

/// `Feature` extends `Core`'s `Host` with a method that takes a `Widget`; each target is what the compiler picks.
@Suite("Names in an extension of another module's type")
struct ExtensionMemberLookupTests {

    struct Lookup: CustomTestStringConvertible {
        let testDescription: String
        let core: String
        let feature: String
        var written = "Widget"
        let target: String
    }

    private static let lookups = [
        Lookup(
            testDescription: "nested by an extension in the member's module",
            core: "public struct Host {}; public struct Widget {}",
            feature: "struct Widget {}; extension Host { struct Widget {} }", target: "Feature.Host.Widget"),
        Lookup(
            testDescription: "nested by an extension, without a top-level namesake there",
            core: "public struct Host {}; public struct Widget {}",
            feature: "extension Host { struct Widget {} }", target: "Feature.Host.Widget"),
        Lookup(
            testDescription: "nested internally by the type and by an extension in the member's module",
            core: "public struct Host { struct Widget {} }",
            feature: "extension Host { struct Widget {} }", target: "Feature.Host.Widget"),
        Lookup(
            testDescription: "nested in the type",
            core: "public struct Host { public struct Widget {} }",
            feature: "struct Widget {}", target: "Core.Host.Widget"),
        Lookup(
            testDescription: "nested in a supertype's supertype",
            core: "open class Root { public struct Widget {} }; open class Base: Root {}; open class Host: Base {}",
            feature: "struct Widget {}", target: "Core.Root.Widget"),
        Lookup(
            testDescription: "nested in the type and its supertype",
            core: "open class Base { public struct Widget {} }; open class Host: Base { public class Widget {} }",
            feature: "struct Widget {}", target: "Core.Host.Widget"),
        Lookup(
            testDescription: "nested, but internal to the type's module",
            core: "public struct Host { struct Widget {} }",
            feature: "struct Widget {}", target: "Feature.Widget"),
        Lookup(
            testDescription: "nested for the whole package",
            core: "public struct Host { package struct Widget {} }",
            feature: "struct Widget {}", target: "Core.Host.Widget"),
        Lookup(
            testDescription: "nested, but private",
            core: "public struct Host { private struct Widget {} }",
            feature: "struct Widget {}", target: "Feature.Widget"),
        Lookup(
            testDescription: "nested by a public extension",
            core: "public struct Host {}; public extension Host { struct Widget {} }",
            feature: "struct Widget {}", target: "Core.Host.Widget"),
        Lookup(
            testDescription: "nested by a public extension of its supertype",
            core: "open class Base {}; public extension Base { struct Widget {} }; open class Host: Base {}",
            feature: "struct Widget {}", target: "Core.Base.Widget"),
        Lookup(
            testDescription: "nested internally by a public extension",
            core: "public struct Host {}; public extension Host { internal struct Widget {} }",
            feature: "struct Widget {}", target: "Feature.Widget"),
        Lookup(
            testDescription: "nested by another file's private extension",
            core: "public struct Host {}",
            feature: "struct Widget {}; private extension Host { struct Widget {} }", target: "Feature.Widget"),
        Lookup(
            testDescription: "another name nested in the type",
            core: "public struct Host { public struct Gadget {} }",
            feature: "struct Widget {}", target: "Feature.Widget"),
        Lookup(
            testDescription: "nested beside the type",
            core: "public struct Outer { public struct Widget {} }; public struct Host {}",
            feature: "struct Widget {}", target: "Feature.Widget"),
        Lookup(
            testDescription: "a dotted name whose first part is nested",
            core: "public struct Host { public struct Widget { public struct Part {} } }",
            feature: "struct Widget { struct Part {} }", written: "Widget.Part", target: "Core.Host.Widget.Part")
    ]

    @Test(arguments: lookups)
    func bindsToTheTypeTheCompilerPicks(lookup: Lookup) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [
            "Package.swift": """
            // swift-tools-version:5.9
            import PackageDescription
            let package = Package(name: "P", targets: [
                .target(name: "Core"), .target(name: "Feature", dependencies: ["Core"])
            ])
            """,
            "Sources/Core/Host.swift": lookup.core,
            "Sources/Feature/Types.swift": "import Core\n\(lookup.feature)",
            "Sources/Feature/Use.swift": "import Core\nextension Host { func use(_ value: \(lookup.written)) {} }"
        ]
        for (path, contents) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }

        let artifact = try await AnalysisService.standard.analyzeProject(at: root, allowedLanguages: [])
        let targets = artifact.relationships.filter { $0.kind == .dependency }.map(\.target)

        #expect(targets == [lookup.target])
    }
}
