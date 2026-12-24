import Testing
@testable import AcaiJVM
@testable import AcaiCore

@Suite("Kotlin Field-Read Extraction")
struct KotlinFieldReadTests {
    let parser = KotlinCodeParser()

    @Test("An untyped property's reads are captured, not only a typed property's")
    func capturesReadsOfUntypedProperties() {
        let source = """
        class Counter {
            var tally = 0
            val typed: Int = 0

            fun total(): Int {
                return tally + typed
            }
        }
        """
        let artifact = parser.parse(source: source, fileName: "Counter.kt")
        let total = artifact.types.first { $0.name == "Counter" }?.members.first { $0.name == "total" }
        #expect(Set(total?.fieldReads.map(\.name) ?? []) == ["tally", "typed"])
    }
}
