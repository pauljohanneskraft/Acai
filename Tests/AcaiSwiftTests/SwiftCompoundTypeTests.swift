import Testing
@testable import AcaiSwift
@testable import AcaiCore

@Suite("Swift tuples, function types and compositions")
struct SwiftCompoundTypeTests {
    private func type(_ spelling: String) -> TypeReference? {
        SwiftCodeParser().parse(source: "struct Holder { var value: \(spelling) }", fileName: "Holder.swift")
            .types.first?.members.first?.type
    }

    @Test func aTupleIsSpelledOnceWithItsLabels() {
        let pair = type("(left: Value, right: [Value]?)")
        #expect(pair?.umlDisplayString() == "(left: Value, right: [Value]?)")
        #expect(pair?.componentTypes == [
            TypeReference(name: "Value"),
            TypeReference(
                name: "Array", genericArguments: [TypeReference(name: "Value")], isOptional: true, isArray: true)
        ])
    }

    @Test(arguments: [
        "(Value) throws -> Tree<Value>", "(Value) async throws(Failure) -> [Value]", "(inout Value) -> Void"
    ])
    func aFunctionTypeKeepsItsEffectsAndGenericArguments(spelling: String) {
        #expect(type(spelling) == TypeReference(name: spelling))
        #expect(type("(\(spelling))?")?.umlDisplayString() == "(\(spelling))?")
    }

    @Test(arguments: ["", "any "])
    func aCompositionIsSpelledOnce(keyword: String) {
        let composition = type("\(keyword)Hashable & Sendable")
        #expect(composition?.umlDisplayString() == "\(keyword)Hashable & Sendable")
        #expect(composition?.componentTypes.map(\.name) == ["Hashable", "Sendable"])
    }

    @Test(arguments: ["any", "some"])
    func aConstrainedExistentialKeepsItsGenericArguments(keyword: String) {
        #expect(type("\(keyword) Repository<Item>") == TypeReference(
            name: "\(keyword) Repository", genericArguments: [TypeReference(name: "Item")]))
    }

    @Test func aTypeOverSeveralLinesIsSpelledOnOne() {
        #expect(type("""
        (
                first: Value, // the first
                second: (Value)
                    -> Void
            )
        """)?.name == "(first: Value, second: (Value) -> Void)")
    }
}
