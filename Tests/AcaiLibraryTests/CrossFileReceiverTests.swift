import Testing
import AcaiCore
import AcaiDiagram
import AcaiLibrary

@Suite("Call receivers whose type another Swift file declares")
struct CrossFileReceiverTests {
    private static let declarations = """
    struct Item { func describe() {}; var isReady: Bool { true } }
    struct Other { func describe() {} }
    protocol Loading {
        func load(from path: String) -> [Item]
        func load(from path: String, limit: Int) -> [Item]
        func find() async throws -> [Item]?
    }
    protocol Caching: Loading {}
    protocol Feeding {
        associatedtype Item
        func feed() -> [Item]
    }
    protocol Refeeding: Feeding { func refeed() -> [Item] }
    struct Tag { func describe() {} }
    struct Shelf {
        struct Tag { func describe() {} }
        var tags: [Tag]
    }
    struct Aliased {
        typealias Item = Other
        var all: [Item]
    }
    protocol Marking {
        associatedtype Mark
        var mark: Mark { get }
    }
    struct Marker: Marking {
        struct Mark { func describe() {} }
        var mark: Mark
    }
    struct Box<Item> {
        struct Slot { var kept: [Item] }
        var contents: [Item]
        var slot: Slot
        var label: Other
        var spares: Box<Item>
    }
    enum Hub {
        struct Slot { func load() -> [Item] { [] } }
    }
    struct Store {
        static let shared = Store()
        var items: [Item]
        var parts: (items: [Item], first: Item, rest: (Item, Int))
        func loader() -> Store { self }
        func load() -> [Item] { items }
        func mixed() -> [Item] { items }
        func mixed(_ count: Int) -> [Other] { [] }
        func reload() -> [Item] { items }
        func reload(_ count: Int) {}
        func names() -> [String] { [] }
        func pair() -> (Item, Other) { (parts.first, Other()) }
        func boxed() -> Box<Other> { fatalError() }
        func feeder() -> Feeding { fatalError() }
        func refeeder() -> Refeeding { fatalError() }
        var shelf: Shelf
        var aliased: Aliased
        var marker: Marker
        func converted<Item>() -> [Item] { [] }
        func convertedPair<Item>() -> (Item, Int) { fatalError() }
    }
    extension Worker {
        var ownItems: [Item] { [] }
        func ownFound() -> [Item]? { nil }
        func ownLoad() -> [Item] { [] }
        func ownFirst() -> Item { items[0] }
        func ownFirst(_ count: Int) -> Item? { nil }
    }
    """

    private func callees(ofBody body: String, isAccessor: Bool) -> [String] {
        callees(ofRunIn: """
        struct Worker {
            let loader: any Loading
            let cache: Caching
            let store: Store
            let spare: Store?
            \(isAccessor ? "var run: Int" : "func run() async throws") {
                \(body)
            }
        }
        """)
    }

    private func callees(ofRunIn worker: String) -> [String] {
        let artifact = SwiftCodeParser().parse(source: Self.declarations, fileName: "Store.swift")
            .merging(with: SwiftCodeParser().parse(source: worker, fileName: "Worker.swift"))
            .resolvingExtensions()
            .resolvingCallSiteReceivers()
        return CallGraphBuilder().build(from: artifact).edges
            .filter { $0.from.contains(".run") && $0.to.contains("describe") }
            .map(\.to)
    }

    @Test(arguments: [
        "loader.load(from: \"a\").forEach { $0.describe() }",
        "loader.load(from: \"a\", limit: 1).filter { $0.isReady }.map { $0.describe() }",
        "cache.load(from: \"a\").forEach { item in item.describe() }",
        "store.items.forEach { $0.describe() }",
        "store.loader().loader().load().sorted().forEach { $0.describe() }",
        "Store.shared.items.forEach { $0.describe() }",
        "Store(items: []).load().forEach { $0.describe() }",
        "Store.init(items: []).load().forEach { $0.describe() }",
        "Hub.Slot().load().forEach { $0.describe() }",
        "spare?.items.forEach { $0.describe() }",
        "(spare?.load() ?? store.load()).forEach { $0.describe() }",
        "(spare?.load() ?? []).forEach { $0.describe() }",
        "let items = spare?.load() ?? store.load(); return items.filter { $0.isReady }.map { $0.describe() }",
        "let items = store.items.filter { $0.isReady }; items.forEach { $0.describe() }",
        "guard let items = try? await loader.find() else { return }; items.forEach { $0.describe() }",
        "guard let items = spare?.items else { return }; items.forEach { $0.describe() }",
        "guard let items = ownFound() else { return }; items.forEach { $0.describe() }",
        "self.ownItems.forEach { $0.describe() }",
        "ownItems.forEach { $0.describe() }",
        "ownLoad().forEach { $0.describe() }",
        "let (items, _, _) = store.parts; items.forEach { $0.describe() }",
        "let (_, first, _) = store.parts; first.describe()",
        "let (_, _, (nested, _)) = store.parts; nested.describe()",
        "let (first, _) = store.pair(); first.describe()",
        "let first = ownFirst(); first.describe()"
    ], [false, true])
    func provenReceiverIsAnEdge(body: String, isAccessor: Bool) {
        #expect(callees(ofBody: body, isAccessor: isAccessor) == ["Item.describe()"])
    }

    @Test(arguments: [
        "store.mixed(1).forEach { $0.describe() }",
        "store.reload().forEach { $0.describe() }",
        "store.names().forEach { $0.describe() }",
        "store.missing().forEach { $0.describe() }",
        "store.boxed().contents.forEach { $0.describe() }",
        "store.converted().forEach { $0.describe() }",
        "let (item, _) = store.convertedPair(); item.describe()",
        "store.feeder().feed().forEach { $0.describe() }",
        "store.refeeder().refeed().forEach { $0.describe() }",
        "store.boxed().slot.kept.forEach { $0.describe() }",
        "store.aliased.all.forEach { $0.describe() }",
        "store.shelf.tags.forEach { $0.describe() }",
        "external.load().forEach { $0.describe() }",
        "ownFound().map { $0.describe() }",
        "(spare?.items).map { $0.describe() }",
        "let items = spare?.items; items.map { $0.describe() }",
        "let items = try? store.load(); items.map { $0.describe() }",
        "store.items.map { $0.isReady }.forEach { $0.describe() }",
        "let (first: _, items: one, rest: _) = store.parts; one.describe()",
        "let items = store.items; items.describe()"
    ], [false, true])
    func unprovenReceiverIsNoEdge(body: String, isAccessor: Bool) {
        #expect(callees(ofBody: body, isAccessor: isAccessor).isEmpty)
    }

    @Test(arguments: [
        "struct Worker<Store: Holding> { let store: Store; func run() { store.items.forEach { $0.describe() } } }",
        "struct Worker { let store: Store; func run() { store.items.forEach { $0.describe() } }; struct Store {} }",
        "struct Worker { let store: Store; typealias Store = Box; func run() { store.items.map { $0.describe() } } }",
        "protocol Worker { associatedtype Store; var store: Store { get } }"
            + "; extension Worker { func run() { store.items.forEach { $0.describe() } } }",
        "struct Worker { func run<Store: Holding>(store: Store) { store.items.forEach { $0.describe() } } }",
        "struct Worker { struct Store {}; struct Inner { func run() { Store().load().forEach { $0.describe() } } } }",
        "struct Worker { enum Hub { struct Slot {} }; func run() { Hub.Slot().load().forEach { $0.describe() } } }"
    ])
    func typeNameOfTheCallersOwnScopeIsNoProjectType(worker: String) {
        #expect(callees(ofRunIn: worker).isEmpty)
    }

    @Test(arguments: [
        "func inner<Store: Holding>(store: Store) { store.items.forEach { $0.describe() } }",
        "struct Store { var items: [Other] = [] }; Store().items.forEach { $0.describe() }",
        "typealias Store = Box; Store.shared.items.forEach { $0.describe() }",
        "enum Store { static let shared = Box() }; let box = Store.shared; box.items.forEach { $0.describe() }",
        "func ownLoad() -> [Other] { [] }; ownLoad().forEach { $0.describe() }",
        "struct Local { let store: External; func call() { self.store.items.forEach { $0.describe() } } }"
    ], [false, true])
    func nameTheBodyDeclaresIsNoProjectType(body: String, isAccessor: Bool) {
        #expect(callees(ofBody: body, isAccessor: isAccessor).isEmpty)
    }

    @Test(arguments: ["get { [] } set(ownItems)", "didSet(ownItems)"])
    func accessorParameterHidesTheProperty(accessor: String) {
        let worker = "struct Worker { var run: [Other] { \(accessor) { ownItems.forEach { $0.describe() } } } }"
        #expect(callees(ofRunIn: worker).isEmpty)
    }

    @Test func accessorParameterEndsWithItsAccessor() {
        let worker = "struct Worker { var run: [Other] { set(ownItems) {}"
            + " get { ownItems.forEach { $0.describe() } } } }"
        #expect(callees(ofRunIn: worker) == ["Item.describe()"])
    }

    @Test(.timeLimit(.minutes(1)))
    func nestedParenthesesCostLinearTime() {
        let nested = String(repeating: "(", count: 18) + "store.items" + String(repeating: ")", count: 18)
        let body = String(repeating: "\(nested).forEach { $0.describe() }\n", count: 60)
        #expect(callees(ofBody: body, isAccessor: false) == ["Item.describe()"])
    }

    @Test func tupleElementsKeepTheirPositions() {
        let body = "let (first, second) = store.pair(); second.describe()"
        #expect(callees(ofBody: body, isAccessor: false) == ["Other.describe()"])
    }

    @Test func memberOfAGenericTypeKeepsItsConcreteType() {
        let body = "let label = store.boxed().spares.label; label.describe()"
        #expect(callees(ofBody: body, isAccessor: false) == ["Other.describe()"])
    }

    @Test func nestedTypeOutranksTheAssociatedTypeItSatisfies() {
        let body = "let mark = store.marker.mark; mark.describe()"
        #expect(callees(ofBody: body, isAccessor: false) == ["Mark.describe()"])
    }

    @Test func unprovenReceiverLeavesCoverageAlone() {
        let artifact = SwiftCodeParser().parse(source: """
        struct Worker {
            let session: Session
            func run() { let task = session.task(); task.resume() }
        }
        """, fileName: "Worker.swift").resolvingCallSiteReceivers()
        #expect(CallGraphBuilder().build(from: artifact).coverage.total == 1)
    }
}
