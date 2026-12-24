import Foundation
import Testing
@testable import AcaiSwift

@Suite("Swift package manifest conditions", .timeLimit(.minutes(1)))
struct SwiftPackageManifestConditionTests {

    /// Answers the host compiler gave this module, so the same on every platform.
    private let active = "canImport(Foundation)"
    private let inactive = "canImport(WinSDK)"

    private func manifest(assembling statements: String) -> SwiftPackageManifest {
        SwiftPackageManifest(source: """
        // swift-tools-version: 6.0
        import PackageDescription

        var extras: [Target] = []
        \(statements)
        let package = Package(
            name: "Demo",
            targets: [.target(name: "Core")] + extras
        )
        """)
    }

    // MARK: - Following a Mutable Target List

    @Test func followsAVarListBuiltWithAppend() {
        let parsed = manifest(assembling: """
        extras.append(.target(name: "UI"))
        extras.append(.testTarget(name: "UITests"))
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "UI", "UITests"])
        #expect(parsed.targets.map(\.kind) == [.regular, .regular, .test])
    }

    @Test func followsAppendContentsOfAndPlusEquals() {
        let parsed = manifest(assembling: """
        let more: [Target] = [.target(name: "UI")]
        extras.append(contentsOf: more)
        extras += [.target(name: "Widgets")]
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "UI", "Widgets"])
    }

    @Test func followsAReassignedVar() {
        let parsed = manifest(assembling: """
        extras.append(.target(name: "Discarded"))
        extras = [.target(name: "UI")]
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "UI"])
    }

    /// `Package(targets:)` takes the array by value, so a later mutation cannot change the layout.
    @Test func aMutationAfterTheInitializerLeavesTheLayoutAlone() {
        let parsed = SwiftPackageManifest(source: """
        var extras: [Target] = [.target(name: "UI")]
        let package = Package(name: "Demo", targets: extras)
        extras.append(.target(name: "Later"))
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["UI"])
    }

    @Test(arguments: [
        "for name in names { extras.append(.target(name: name)) }",
        "if needsUI { extras.append(.target(name: \"UI\")) }",
        "extras.sort { $0.name < $1.name }",
        "extras.removeAll()",
        "collect(&extras)",
        "let build = { extras.append(.target(name: \"UI\")) }"
    ])
    func aMutationTheReaderCannotFollowIsIncomplete(statement: String) {
        let parsed = manifest(assembling: statement)
        #expect(parsed.incompleteReason != nil)
        #expect(parsed.targets.isEmpty)
    }

    @Test(arguments: [
        """
        var extras: [Target] = []
        #if compiler(>=6.4)
        extras.append(.target(name: "New"))
        #elseif compiler(>=6.3)
        extras.append(.target(name: "Old"))
        #endif
        let package = Package(name: "Demo", targets: extras)
        """,
        """
        // swift-tools-version: 5.9
        var extras: [Target] = [.target(name: "Core")]
        #if swift(>=6.0)
        extras.append(.target(name: "Six"))
        #endif
        let package = Package(name: "Demo", targets: extras)
        """,
        """
        var extras: [Target] = [.target(name: "Core"), .target(name: "UI")]
        extras[1] = .target(name: "Other")
        let package = Package(name: "Demo", targets: extras)
        """,
        """
        var extras: [Target] = [.target(name: "Core")]
        extras[0].name = "Other"
        let package = Package(name: "Demo", targets: extras)
        """,
        """
        func addTests() { extras.append(.testTarget(name: "CoreTests")) }
        var extras: [Target] = [.target(name: "Core")]
        addTests()
        let package = Package(name: "Demo", targets: extras)
        """,
        """
        var extras: [Target] = [.target(name: "Core")]
        addTests()
        let package = Package(name: "Demo", targets: extras)
        func addTests() { extras.append(.testTarget(name: "CoreTests")) }
        """
    ])
    func aTargetListChangedOutsideTheFollowedShapesIsIncomplete(source: String) {
        let parsed = SwiftPackageManifest(source: source)
        #expect(parsed.incompleteReason != nil)
        #expect(parsed.targets.isEmpty)
    }

    @Test func theReasonNamesTheUseItCouldNotFollow() {
        let parsed = manifest(assembling: "extras.sort { $0.name < $1.name }")
        #expect(
            parsed.incompleteReason
                == "`extras` is used in `extras.sort { $0.name < $1.name }`, which the reader does not follow"
        )
    }

    /// A parsed `a = b + c` is flat, so the whole right-hand side must be folded.
    @Test func followsAnAssignmentOfAConcatenation() {
        let parsed = manifest(assembling: """
        let core: [Target] = [.target(name: "UI")]
        extras = core + [.target(name: "Widgets")] + [.testTarget(name: "UITests")]
        extras += core + [.target(name: "Extra")]
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "UI", "Widgets", "UITests", "UI", "Extra"])
    }

    @Test(arguments: ["[Target]()", "Array<Target>()", "[]"])
    func followsAListStartedEmpty(initializer: String) {
        let parsed = SwiftPackageManifest(source: """
        var extras = \(initializer)
        extras.append(.target(name: "UI"))
        let package = Package(name: "Demo", targets: [.target(name: "Core")] + extras)
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "UI"])
    }

    @Test func anAppendOfSomethingOtherThanATargetCallIsIncomplete() {
        #expect(manifest(assembling: "extras.append(makeTarget())").incompleteReason != nil)
        #expect(manifest(assembling: "extras += namedTargets").incompleteReason != nil)
    }

    // MARK: - Evaluating #if for the Host

    @Test func takesTheActiveBranchOfAnIfElse() {
        let taken = manifest(assembling: """
        #if \(active)
        extras.append(.target(name: "Taken"))
        #else
        extras.append(.target(name: "Skipped"))
        #endif
        """)
        #expect(taken.incompleteReason == nil)
        #expect(taken.targets.map(\.name) == ["Core", "Taken"])

        let fallback = manifest(assembling: """
        #if \(inactive)
        extras.append(.target(name: "Skipped"))
        #else
        extras.append(.target(name: "Taken"))
        #endif
        """)
        #expect(fallback.incompleteReason == nil)
        #expect(fallback.targets.map(\.name) == ["Core", "Taken"])
    }

    @Test func takesTheFirstActiveBranchOfAnElseIfChain() {
        let parsed = manifest(assembling: """
        #if \(inactive)
        extras.append(.target(name: "First"))
        #elseif \(active)
        extras.append(.target(name: "Second"))
        #elseif \(active)
        extras.append(.target(name: "Third"))
        #else
        extras.append(.target(name: "Fallback"))
        #endif
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "Second"])
    }

    @Test func evaluatesANestedIfConfig() {
        let parsed = manifest(assembling: """
        #if \(active)
        extras.append(.target(name: "Outer"))
        #if \(inactive)
        extras.append(.target(name: "InnerSkipped"))
        #else
        extras.append(.target(name: "Inner"))
        #endif
        #endif
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core", "Outer", "Inner"])
    }

    @Test func readsAPackageInitializerGuardedByAnIfConfig() {
        let parsed = SwiftPackageManifest(source: """
        #if \(inactive)
        let package = Package(name: "Demo", targets: [.target(name: "Windows")])
        #else
        let package = Package(name: "Demo", targets: [.target(name: "Portable")])
        #endif
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Portable"])
    }

    @Test(arguments: ["DEBUG", "hasFeature(ExistentialAny)", "hasAttribute(available)", "canImport(Unvended)"])
    func aConditionNoHostAnswerSettlesKeepsTheFallback(condition: String) {
        let parsed = manifest(assembling: """
        #if \(condition)
        extras.append(.target(name: "Conditional"))
        #endif
        """)
        #expect(parsed.targets.isEmpty)
        #expect(parsed.incompleteReason?.contains("cannot be evaluated") == true)
    }

    @Test(arguments: [
        "let package = Package(name: \"Demo\", targets: [.target(name: \"Core\")])",
        "var extras: [Target] = [.target(name: \"Core\")]\nlet package = Package(name: \"Demo\", targets: extras)"
    ])
    func anUnsettledConditionAwayFromTheTargetsIsIgnored(package: String) {
        let parsed = SwiftPackageManifest(source: """
        #if DEBUG
        let verbose = true
        #endif
        \(package)
        """)
        #expect(parsed.incompleteReason == nil)
        #expect(parsed.targets.map(\.name) == ["Core"])
    }

    @Test func anUnsettledConditionAroundThePackageCallIsIncomplete() {
        let parsed = SwiftPackageManifest(source: """
        #if DEBUG
        let package = Package(name: "Demo", targets: [.target(name: "Debug")])
        #else
        let package = Package(name: "Demo", targets: [.target(name: "Release")])
        #endif
        """)
        #expect(parsed.incompleteReason?.contains("`#if DEBUG`") == true)
        #expect(parsed.targets.isEmpty)
    }

    @Test func theHostsOwnModuleAvailabilityDecidesCanImport() {
        let parsed = manifest(assembling: """
        #if canImport(SwiftUI)
        extras.append(.target(name: "UI"))
        #endif
        """)
        #expect(parsed.incompleteReason == nil)
        #if canImport(SwiftUI)
        #expect(parsed.targets.map(\.name) == ["Core", "UI"])
        #else
        #expect(parsed.targets.map(\.name) == ["Core"])
        #endif
    }
}
