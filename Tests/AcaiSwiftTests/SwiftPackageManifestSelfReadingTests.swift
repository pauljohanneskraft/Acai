import Foundation
import Testing
import AcaiCore
@testable import AcaiSwift

/// Acai's own `Package.swift` builds its target list from `var` arrays behind `#if
/// canImport(SwiftUI)`, so it is the manifest shape this reader exists for.
@Suite("Swift package manifest, read against this repository", .timeLimit(.minutes(1)))
struct SwiftPackageManifestSelfReadingTests {
    private let repositoryRoot = URL(fileURLWithPath: "\(#filePath)")
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func ownManifest() throws -> SwiftPackageManifest {
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent("Package.swift"), encoding: .utf8
        )
        return SwiftPackageManifest(source: source)
    }

    @Test func resolvesItsOwnTargetListForTheHost() throws {
        let parsed = try ownManifest()
        #expect(parsed.incompleteReason == nil)
        let names = Set(parsed.targets.map(\.name))
        #expect(names.isSuperset(of: ["AcaiCore", "AcaiSwift", "AcaiLibrary", "AcaiCLI", "AcaiSwiftTests"]))
        #expect(parsed.targets.first { $0.name == "AcaiSwiftTests" }?.kind == .test)
        // `AcaiRender` is appended inside `#if canImport(SwiftUI)`, so the host decides.
        #if canImport(SwiftUI)
        #expect(names.contains("AcaiRender"))
        #else
        #expect(!names.contains("AcaiRender"))
        #endif
    }

    @Test func discoversItsOwnSourcesFromTheManifestRatherThanTheFolders() throws {
        let specs = SwiftPackageManagerDetector().discoverSourceSpecs(at: repositoryRoot, requestedLanguages: [])
        let spec = try #require(specs.first)
        #expect(specs.count == 1)
        #expect(!spec.diagnostics.contains { $0.kind == .incompleteDiscovery })
        let examples = repositoryRoot.appendingPathComponent("Examples").path
        #expect(!spec.sourceDirs.contains { $0.path.hasPrefix(examples) })
    }
}
