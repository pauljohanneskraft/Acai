import Testing
import AcaiCore
import AcaiLibrary

@Suite("The contract normaliser keeps a type's generic arguments")
struct ContractNormalizerTests {
    private let normalizer = ContractNormalizer(configuration: JSCodeParser().configuration)

    @Test("Promise<number> and number normalise differently")
    func wrappedPrimitiveDiffersFromItsArgument() {
        let number = TypeReference(name: "number")
        let promise = TypeReference(name: "Promise", genericArguments: [number])

        #expect(normalizer.typeName(of: promise) != normalizer.typeName(of: number))
        #expect(normalizer.typeName(of: promise) == "#primitive<#primitive>")
    }

    @Test("Item[] and Array<Item> normalise alike")
    func arraySpellingsAgree() {
        let suffixed = TypeReference(name: "Item", isArray: true)
        let generic = TypeReference(name: "Array", genericArguments: [TypeReference(name: "Item")])

        #expect(normalizer.typeName(of: suffixed) == "#collection<Item>")
        #expect(normalizer.typeName(of: generic) == "#collection<Item>")
    }

    @Test("generic arguments survive arrays, optionals, qualified names and nesting", arguments: [
        (TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item")]), "Box<Item>"),
        (TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item")], isArray: true),
         "#collection<Box<Item>>"),
        (TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item")], isOptional: true), "Box<Item>?"),
        (TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item", isOptional: true)]), "Box<Item?>"),
        (TypeReference(name: "Item", isOptional: true, isArray: true), "#collection<Item>?"),
        (TypeReference(name: "store.Box", genericArguments: [TypeReference(name: "store.Item")]), "Box<Item>"),
        (TypeReference(
            name: "Pair",
            genericArguments: [
                TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item")]),
                TypeReference(name: "string")
            ]),
         "Pair<Box<Item>,#primitive>")
    ])
    func genericArgumentsSurvive(reference: TypeReference, expected: String) {
        #expect(normalizer.typeName(of: reference) == expected)
    }
}
