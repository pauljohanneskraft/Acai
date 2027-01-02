import Foundation
import Testing
@testable import AcaiCore

@Suite("Core: types made of components")
struct CompoundTypeReferenceTests {
    private let pair = TypeReference(name: "(left: Engine, right: Wheel?)", componentTypes: [
        TypeReference(name: "Engine"), TypeReference(name: "Wheel", isOptional: true)
    ])

    private func type(_ name: String, members: [Member] = []) -> TypeDeclaration {
        TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: .struct, accessLevel: .internal, members: members)
    }

    @Test func componentsSurviveARoundTrip() throws {
        let decoded = try JSONDecoder().decode(TypeReference.self, from: JSONEncoder().encode(pair))
        #expect(decoded == pair)
    }

    @Test func aCompoundIsHeldThroughItsComponentsAlone() {
        let car = type("Car", members: [Member(name: "pair", kind: .property, accessLevel: .internal, type: pair)])
        let artifact = CodeArtifact(
            metadata: .init(sourceLanguage: .swift), types: [car, type("Engine"), type("Wheel")], relationships: [])
        let edges = artifact.enriched().relationships
        #expect(edges.map(\.target).sorted() == ["Engine", "Wheel"])
        #expect(edges.first { $0.target == "Wheel" }?.targetLabel == "0..1")
    }
}
