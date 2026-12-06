import Foundation
import Testing
@testable import AcaiSwift

/// Reading a `Package.swift` that assembles its targets: `#if` evaluated for the host, and `let`
/// and `var` bindings followed through `=`, `+=` and `.append`.
@Suite("Swift package manifest conditions", .timeLimit(.minutes(1)))
struct SwiftPackageManifestConditionTests {

    /// Both are answers the host compiler gave while this test's own module was compiled, so they
    /// are the same on every platform Acai runs on.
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
        "let build = { extras.append(.target(name: \"UI\")) }",
    ])
    func aMutationTheReaderCannotFollowIsIncomplete(statement: String) {
        let parsed = manifest(assembling: statement)
        #expect(parsed.incompleteReason != nil)
        #expect(parsed.targets.isEmpty)
    }

    /// A parsed `a = b + c` is flat — a name, an operator and two more operands — so the whole
    /// right-hand side has to be folded, not just its first element.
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

    /// The `#if` is stripped before the `Package(…)` calls are counted, so two spellings of the
    /// same package read as one rather than as a manifest with two initializers.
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
        #expect(parsed.incompleteReason?.contains("could not be evaluated") == true)
    }

    /// `canImport` is answered the way the host answered it for this test's own module.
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
