import Testing
@testable import AcaiSwift
@testable import AcaiCore

/// Element-type binding for an iteration closure's parameter, over every receiver shape proving one.
@Suite("Swift: Iteration-Closure Parameter Binding")
struct SwiftIterationClosureTests {
    let parser = SwiftCodeParser()

    private func callSites(in source: String, of methodName: String) -> [CallSite] {
        let artifact = parser.parse(source: source, fileName: "Worker.swift")
        let worker = artifact.types.first { $0.name == "Worker" }
        return worker?.members.first { $0.name == methodName }?.callSites ?? []
    }

    /// A local array declared with an `[Element]` annotation.
    @Test func bindsParameterToLocalArrayElementType() {
        let sites = callSites(in: """
        struct Item { func describe() {} }
        struct Worker {
            func run() {
                let items: [Item] = []
                items.forEach { $0.describe() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
    }

    /// An array-typed parameter of the enclosing function.
    @Test func bindsParameterToFunctionParameterElementType() {
        let sites = callSites(in: """
        struct Item { func describe() {} }
        struct Worker {
            func run(items: [Item]) {
                items.map { $0.describe() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
    }

    /// `filter` answers with the element type it was called on, so the `map` parameter is still it.
    @Test func bindsParameterThroughElementPreservingChain() {
        let sites = callSites(in: """
        struct Item { func describe() {} var isReady: Bool { true } }
        struct Worker {
            func run(items: [Item]) {
                items.filter { $0.isReady }.sorted().map { $0.describe() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
    }

    /// `map` is not element-preserving, so a parameter bound through one is not the outer element.
    @Test func doesNotBindParameterThroughMappedChain() {
        let sites = callSites(in: """
        struct Item { func describe() {} func other() -> Int { 0 } }
        struct Worker {
            func run(items: [Item]) {
                items.map { $0.other() }.forEach { $0.describe() }
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
    }

    /// A named single closure parameter is bound the same way the implicit `$0` is.
    @Test func bindsNamedSingleClosureParameter() {
        let sites = callSites(in: """
        struct Item { func describe() {} }
        struct Worker {
            func run(items: [Item]) {
                items.forEach { item in item.describe() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
    }

    /// A closure binding several parameters names no single element, so nothing is bound.
    @Test func bindsNothingForMultiParameterClosure() {
        let sites = callSites(in: """
        struct Item { func rank() -> Int { 0 } }
        struct Worker {
            func run(items: [Item]) {
                items.sorted { first, second in first.rank() < second.rank() }
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.receiver == .type("Item") })
    }

    /// The enclosing type's own `[Element]`-returning method, called directly and through a local.
    @Test func bindsParameterToArrayReturningMethodElementType() {
        let sites = callSites(in: """
        struct Item { func describe() {} }
        struct Worker {
            func makeItems() -> [Item] { [] }
            func run() {
                makeItems().forEach { $0.describe() }
                let items = makeItems()
                items.forEach { $0.report() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
        #expect(sites.contains { $0.methodName == "report" && $0.receiver == .type("Item") })
    }

    /// A nested closure takes `$0` over, so its calls are not attributed to the outer element type.
    @Test func bindsNothingForNestedClosureRebindingTheParameter() {
        let sites = callSites(in: """
        struct Item { func describe() {} var children: [Item] { [] } }
        struct Worker {
            func run(items: [Item]) {
                items.forEach { $0.describe() }
                items.forEach { outer in outer.children.map { $0.hidden() } }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "describe" && $0.receiver == .type("Item") })
        #expect(!sites.contains { $0.methodName == "hidden" && $0.receiver == .type("Item") })
    }
}
