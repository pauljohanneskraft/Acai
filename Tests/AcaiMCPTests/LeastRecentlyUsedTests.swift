import Testing
@testable import AcaiMCP

@Suite("Least Recently Used")
struct LeastRecentlyUsedTests {
    @Test func aRemovedValueNoLongerTakesUpCapacity() {
        var values = LeastRecentlyUsed<String, Int>(capacity: 2)
        values.insert(1, for: "kept")
        values.insert(2, for: "removed")
        values.removeAll { key, _ in key == "removed" }
        values.insert(3, for: "new")
        #expect(values.value(for: "kept") == 1)
        #expect(values.value(for: "removed") == nil)
        #expect(values.value(for: "new") == 3)
        #expect(values.count == 2)
    }
}
