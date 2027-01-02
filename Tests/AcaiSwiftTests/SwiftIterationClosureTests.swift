import Testing
@testable import AcaiSwift
@testable import AcaiCore

@Suite("Swift: Iteration-Closure Parameter Binding")
struct SwiftIterationClosureTests {
    let parser = SwiftCodeParser()

    private func callSites(in source: String, of methodName: String) -> [CallSite] {
        let artifact = parser.parse(source: source, fileName: "Worker.swift")
        let worker = artifact.types.first { $0.name == "Worker" }
        return worker?.members.first { $0.name == methodName }?.callSites ?? []
    }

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

    @Test func rebindingAnArrayLocalReplacesItsElementType() {
        let sites = callSites(in: """
        struct Item { func convert() -> Other { Other() } func refresh() {} }
        struct Worker {
            func run(items: [Item]) {
                let items = items.map { $0.convert() }
                items.forEach { $0.refresh() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "convert" && $0.receiver == .type("Item") })
        #expect(!sites.contains { $0.methodName == "refresh" && $0.receiver == .type("Item") })
    }

    @Test(arguments: [
        "guard let items = load() else { return }\n        items.forEach { $0.refresh() }",
        "for items in groups { items.forEach { $0.refresh() } }",
        "groups.forEach { items in items.forEach { $0.refresh() } }",
        "perform { items in items.forEach { $0.refresh() } }",
        "if let items = others { _ = items } else { items.forEach { $0.check() } }"
    ])
    func shadowingBindingsNeverInheritAnOuterElementType(body: String) {
        let sites = callSites(in: """
        struct Item { func refresh() {} func check() {} }
        struct Other { func refresh() {} func check() {} }
        struct Worker {
            func run(items: [Item], groups: [Group], flag: Bool, others: [Other]?) {
                \(body)
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "refresh" && $0.receiver == .type("Item") })
        #expect(!sites.contains { $0.receiver == .type("Other") })
    }

    @Test func elseBranchKeepsTheOuterElementType() {
        let sites = callSites(in: """
        struct Item { func refresh() {} }
        struct Worker {
            func run(items: [Item], flag: Bool) {
                if flag { let items: [Other] = []; _ = items } else { items.forEach { $0.refresh() } }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "refresh" && $0.receiver == .type("Item") })
    }

    @Test func annotatedRebindingIsRecordedAfterItsInitializer() {
        let sites = callSites(in: """
        struct Item { func convert() -> Other { Other() } }
        struct Other { func finish() {} }
        struct Worker {
            func run(items: [Item]) {
                let items: [Other] = items.map { $0.convert() }
                items.forEach { $0.finish() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "convert" && $0.receiver == .type("Item") })
        #expect(!sites.contains { $0.methodName == "convert" && $0.receiver == .type("Other") })
        #expect(sites.contains { $0.methodName == "finish" && $0.receiver == .type("Other") })
    }

    @Test(arguments: [
        "items.forEach { item in let item = item.convert(); item.launch() }",
        "items.forEach { item in if let item = item.child { item.launch() } }"
    ])
    func namedParameterReboundInTheBodyIsNotTheElement(body: String) {
        let sites = callSites(in: """
        struct Item { func convert() -> Other { Other() } var child: Other? { nil } func launch() {} }
        struct Worker {
            func run(items: [Item]) {
                \(body)
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "launch" && $0.receiver == .type("Item") })
    }

    @Test func nestedFunctionParametersStayInsideIt() {
        let sites = callSites(in: """
        struct Item { func run() {} }
        struct Other { func run() {} }
        struct Worker {
            func run(items: [Item]) {
                func inner(items: [Other]) {}
                items.forEach { $0.run() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "run" && $0.receiver == .type("Item") })
        #expect(!sites.contains { $0.receiver == .type("Other") })
    }

    @Test func overloadReturningAnotherShapeBindsNothing() {
        let sites = callSites(in: """
        struct Item { func run() {} }
        struct Worker {
            func things() -> [Item] { [] }
            func things(_ count: Int) -> Bag { Bag() }
            func run() {
                things(1).forEach { $0.run() }
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "run" && $0.receiver == .type("Item") })
    }

    @Test func optionalArrayBindsOnlyThroughOptionalChaining() {
        let sites = callSites(in: """
        struct Item { func reversed() -> Item { self } func refresh() {} }
        struct Worker {
            func run(items: [Item]?) {
                _ = items.map { $0.reversed() }
                items?.forEach { $0.refresh() }
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "reversed" && $0.receiver == .type("Item") })
        #expect(sites.contains { $0.methodName == "refresh" && $0.receiver == .type("Item") })
    }

    @Test func nestedImplicitClosureTakesOverTheShorthandParameter() {
        let sites = callSites(in: """
        struct Item { func describe() {} var children: [Child] { [] } }
        struct Worker {
            func run(items: [Item]) {
                items.forEach { $0.children.map { $0.hidden() } }
            }
        }
        """, of: "run")
        #expect(!sites.contains { $0.methodName == "hidden" && $0.receiver == .type("Item") })
    }

    @Test func bindsLocalInitialisedFromAResolvableReceiver() {
        let sites = callSites(in: """
        struct Item { var isReady: Bool { true } func run() {} }
        struct Worker {
            func run(items: [Item]) {
                let ready = items.filter { $0.isReady }
                ready.forEach { $0.run() }
            }
        }
        """, of: "run")
        #expect(sites.contains { $0.methodName == "run" && $0.receiver == .type("Item") })
    }

    @Test func aClosureParameterIsNoReferenceToTheMethodOfTheSameName() {
        let artifact = SwiftCodeParser().parse(source: """
        class Ledger {
            var balance = 0
            var totals: [Int] = []
            func settle() { totals.forEach { total in balance += total } }
            func total(of ledger: Ledger) -> Int { 0 }
        }
        """, fileName: "Ledger.swift")
        let settle = artifact.types.first?.members.first { $0.name == "settle" }
        #expect(settle?.callSites.map(\.methodName) == ["forEach"])
    }
}
