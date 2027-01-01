import Foundation
import Testing
@testable import AcaiLibrary
import AcaiTestSupport

/// Indexes Acai's own sources: a large, many-module Swift codebase whose type names repeat across
/// modules (`AcaiCLI.ThemeOption`, `AcaiMCP.ThemeOption`), which a hand-written fixture can't match.
@Suite("Self-analysis", .timeLimit(.minutes(5)))
struct SelfAnalysisTests {
    private let packageRoot = RepositoryPaths().root

    /// Modules behind the manifest's `#if canImport(SwiftUI)` are absent on other hosts.
    private var smallestPackage: (types: Int, modules: Int) {
        #if canImport(SwiftUI)
        (1_000, 18)
        #else
        (600, 16)
        #endif
    }

    private func analyzeAcai() async throws -> CodeArtifact {
        try await AnalysisService.standard.analyzeProject(
            at: packageRoot, allowedLanguages: [.swift]
        ) { path in
            path.hasPrefix("Sources/")
        }
    }

    /// Reads `Sources` without the manifest, which leaves the macOS-only modules out on Linux.
    @Test("No module cycle joins the app and its git library, which shares only a type's name with it")
    func theGitLibraryDependsOnNoAcaiModule() async throws {
        let artifact = try await AnalysisService.standard.analyzeProject(
            at: packageRoot.appendingPathComponent("Sources"), allowedLanguages: [.swift]
        ) { path in
            ["AcaiGit/", "AcaiApp/GitHub/", "AcaiApp/Remote/"].contains { path.hasPrefix($0) }
        }
        let git = try #require(artifact.computeMetrics().modules.first { $0.name == "AcaiGit" })
        #expect(git.afferentCoupling > 0)
        #expect(git.efferentCoupling == 0)
    }

    @Test("Every type in Acai has its own id, and the diagrams that index by id build")
    func indexesAcaiItself() async throws {
        let artifact = try await analyzeAcai()
        let types = artifact.flattened()

        let duplicates = Dictionary(grouping: types, by: \.id).filter { $0.value.count > 1 }.keys.sorted()
        #expect(duplicates.isEmpty, "duplicate type ids: \(duplicates.prefix(20))")
        #expect(types.count > smallestPackage.types)
        #expect(Set(types.map(\.idScope.module)).count >= smallestPackage.modules)
        // A generated `App/Acai.xcodeproj` is a second project root, which project-qualifies every module.
        let modules = ModuleMap(artifact: artifact)
        let themeOptions = types.filter { $0.name == "ThemeOption" }
        let themeModules = themeOptions.compactMap { $0.module?.components(separatedBy: "/").last }
        #expect(themeModules.sorted() == ["AcaiCLI", "AcaiMCP"])
        #expect(themeOptions.allSatisfy {
            $0.id == "\(modules.module(forFilePath: $0.location?.filePath ?? "")).ThemeOption"
        })

        let callGraph = CallGraphBuilder().build(from: artifact)
        #expect(!callGraph.edges.isEmpty)

        var options = ClassDiagramOptions(languages: artifact.standardLanguageResolver)
        options.groupBy = .byDirectory
        #expect(!ClassDiagramDOTRenderer(options: options).generate(from: artifact).isEmpty)
    }
}
