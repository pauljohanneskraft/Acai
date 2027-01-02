import Testing
@testable import AcaiSwift
@testable import AcaiCore

@Suite("Swift Field-Read Extraction")
struct SwiftFieldReadTests {
    let parser = SwiftCodeParser()

    private func member(_ name: String, in source: String) -> Member? {
        let artifact = parser.parse(source: source, fileName: "Test.swift")
        return artifact.types.first?.members.first { $0.name == name }
    }

    @Test func bareAndSelfQualifiedReadsAreCaptured() {
        // Reads are captured in expression position; like call sites, a local's own initializer isn't
        // walked, since the extractor skips local `let`/`var` declarations inside a body.
        let source = """
        class Counter {
            var total: Int = 0
            var label: String = ""
            func describe() -> String {
                return self.label + String(total)
            }
        }
        """
        let reads = member("describe", in: source)?.fieldReads ?? []
        let names = Set(reads.map(\.name))
        #expect(names.contains("total"))
        #expect(names.contains("label"))
        #expect(reads.allSatisfy { $0.receiver == nil })
    }

    @Test func nonPropertyIdentifiersAreNotCaptured() {
        let source = """
        class Counter {
            var total: Int = 0
            func add(delta: Int) -> Int {
                return delta
            }
        }
        """
        let reads = member("add", in: source)?.fieldReads ?? []
        #expect(reads.isEmpty)
    }

    @Test func explicitAndBareSelfCallsBothRecordAsSelfDispatch() {
        // Both `self.helper()` and a bare `helper()` are recorded as `.selfDispatch`; the parser can't
        // tell an implicit-self method call from a free function at single-file parse time, so it emits
        // the optimistic receiver and the whole-artifact resolvers disambiguate self vs. free.
        let source = """
        class Worker {
            func run() {
                self.helper()
                other()
            }
            func helper() {}
            func other() {}
        }
        """
        let calls = member("run", in: source)?.callSites ?? []
        #expect(calls.contains { $0.methodName == "helper" && $0.receiver == .selfDispatch })
        #expect(calls.contains { $0.methodName == "other" && $0.receiver == .selfDispatch })
    }

    @Test(arguments: ["let journal = Journal.open()", "let (journal, count) = Journal.openCounted()"])
    func aPropertyWithoutAWrittenTypeIsRead(property: String) {
        let reads = member("deposit", in: "class Ledger { \(property); func deposit() { journal.append() } }")
        #expect(reads?.fieldReads.map(\.name) == ["journal"])
    }

    @Test(arguments: [
        "var journal: Journal",
        """
        #if DEBUG
        var journal: Journal
        #endif
        """
    ])
    func aPropertyDeclaredBelowItsReaderIsRead(property: String) {
        let reads = member("deposit", in: """
        class Ledger {
            func deposit() { journal.append() }
            \(property)
        }
        """)
        #expect(reads?.fieldReads.map(\.name) == ["journal"])
    }

    @Test(arguments: ["get { 0 } set(amount)", "willSet(amount)", "didSet(amount)"])
    func anAccessorsParameterIsNoReadOfThePropertyOfTheSameName(accessor: String) {
        let limit = member("limit", in: """
        class Ledger {
            var balance = 0
            var amount = 1
            var limit: Int { \(accessor) { balance = amount } }
        }
        """)
        #expect(limit?.fieldReads.map(\.name) == ["balance"])
    }

    @Test func aProtocolExtensionReadsTheProtocolsRequirement() {
        let artifact = parser.parse(source: """
        protocol Ledger { var journal: Journal { get } }
        extension Ledger { func deposit() { journal.append() } }
        """, fileName: "Ledger.swift")
        let deposit = artifact.types.last?.members.first { $0.name == "deposit" }
        #expect(deposit?.fieldReads.map(\.name) == ["journal"])
    }
}
