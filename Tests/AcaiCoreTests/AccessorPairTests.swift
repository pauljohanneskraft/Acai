import Testing
@testable import AcaiCore

@Suite("Collapsing accessor pairs")
struct AccessorPairTests {

    private func getter(
        _ name: String,
        type: String? = nil,
        line: Int,
        accessLevel: AccessLevel = .public,
        modifiers: [Modifier] = []
    ) -> Member {
        Member(
            name: name,
            kind: .property,
            accessLevel: accessLevel,
            modifiers: modifiers,
            type: type.map { TypeReference(name: $0) },
            isComputed: true,
            location: SourceLocation(filePath: "f", line: line, column: 1)
        )
    }

    private func setter(
        _ name: String,
        parameterType: String? = nil,
        line: Int,
        accessLevel: AccessLevel = .public
    ) -> Member {
        Member(
            name: name,
            kind: .property,
            accessLevel: accessLevel,
            type: nil,
            parameters: [Parameter(internalName: "value", type: parameterType.map { TypeReference(name: $0) })],
            isComputed: true,
            location: SourceLocation(filePath: "f", line: line, column: 1)
        )
    }

    @Test func aPairBecomesOnePropertyAtTheGettersPosition() {
        let members = [getter("width", type: "Int", line: 2), setter("width", parameterType: "Int", line: 5)]
        let collapsed = members.collapsingAccessorPairs
        #expect(collapsed.count == 1)
        #expect(collapsed[0].type?.name == "Int")
        #expect(collapsed[0].location?.line == 2)
        #expect(collapsed[0].parameters.isEmpty)
        #expect(!collapsed[0].modifiers.contains(.readonly))
    }

    /// A setter may be declared before its getter; the getter still supplies type and location.
    @Test func declarationOrderDoesNotDecideWhichAccessorWins() {
        let members = [setter("width", parameterType: "String", line: 2), getter("width", type: "Int", line: 7)]
        let collapsed = members.collapsingAccessorPairs
        #expect(collapsed.count == 1)
        #expect(collapsed[0].type?.name == "Int")
        #expect(collapsed[0].location?.line == 7)
    }

    @Test func anUntypedGetterTakesTheSettersParameterType() {
        let members = [getter("width", line: 2), setter("width", parameterType: "Double", line: 5)]
        #expect(members.collapsingAccessorPairs[0].type?.name == "Double")
    }

    @Test func aGetterWithNoSetterBecomesReadonly() {
        let collapsed = [getter("width", type: "Int", line: 2)].collapsingAccessorPairs
        #expect(collapsed.count == 1)
        #expect(collapsed[0].modifiers.contains(.readonly))
    }

    @Test func aPairDropsAReadonlyTheGetterCarried() {
        let members = [
            getter("width", type: "Int", line: 2, modifiers: [.readonly]),
            setter("width", parameterType: "Int", line: 5)
        ]
        #expect(!members.collapsingAccessorPairs[0].modifiers.contains(.readonly))
    }

    @Test func aNarrowerSetterIsRecordedAsTheSetAccessLevel() {
        let members = [
            getter("width", type: "Int", line: 2, accessLevel: .public),
            setter("width", parameterType: "Int", line: 5, accessLevel: .private)
        ]
        #expect(members.collapsingAccessorPairs[0].setAccessLevel == .private)
    }

    @Test func storedPropertiesAndMethodsPassThroughUntouched() {
        let stored = Member(name: "count", kind: .property, accessLevel: .public, type: TypeReference(name: "Int"))
        let method = Member(name: "width", kind: .method, accessLevel: .public)
        let collapsed = [stored, method].collapsingAccessorPairs
        #expect(collapsed == [stored, method])
    }

    /// A method sharing the accessor's name is a different member and must not be folded into it.
    @Test func aMethodOfTheSameNameIsNotFoldedIn() {
        let method = Member(name: "width", kind: .method, accessLevel: .public)
        let members = [getter("width", type: "Int", line: 2), method]
        let collapsed = members.collapsingAccessorPairs
        #expect(collapsed.count == 2)
        #expect(collapsed.filter { $0.kind == .method }.count == 1)
    }

    @Test func twoDistinctAccessorPropertiesStayDistinct() {
        let members = [
            getter("width", type: "Int", line: 2),
            setter("width", parameterType: "Int", line: 4),
            getter("height", type: "Int", line: 6)
        ]
        let collapsed = members.collapsingAccessorPairs
        #expect(collapsed.map(\.name) == ["width", "height"])
        #expect(collapsed[1].modifiers.contains(.readonly))
    }
}
