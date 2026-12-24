import Testing
@testable import AcaiCore

@Suite("Folding property accessors")
struct PropertyAccessorsTests {

    private struct Declared {
        let member: Member
        let role: AccessorRole?
    }

    private func getter(
        _ name: String,
        type: String? = nil,
        line: Int,
        accessLevel: AccessLevel = .public,
        modifiers: [Modifier] = []
    ) -> Declared {
        Declared(member: Member(
            name: name,
            kind: .property,
            accessLevel: accessLevel,
            modifiers: modifiers,
            type: type.map { TypeReference(name: $0) },
            isComputed: true,
            location: SourceLocation(filePath: "f", line: line, column: 1)
        ), role: .getter)
    }

    private func setter(
        _ name: String,
        parameterType: String? = nil,
        line: Int,
        accessLevel: AccessLevel = .public,
        modifiers: [Modifier] = []
    ) -> Declared {
        Declared(member: Member(
            name: name,
            kind: .property,
            accessLevel: accessLevel,
            modifiers: modifiers,
            type: nil,
            parameters: [Parameter(internalName: "value", type: parameterType.map { TypeReference(name: $0) })],
            isComputed: true,
            location: SourceLocation(filePath: "f", line: line, column: 1)
        ), role: .setter)
    }

    private func plain(_ member: Member) -> Declared {
        Declared(member: member, role: nil)
    }

    private func folded(_ declared: [Declared]) -> [Member] {
        var accessors = PropertyAccessors()
        for (index, entry) in declared.enumerated() {
            if let role = entry.role { accessors.record(role, at: index) }
        }
        return accessors.folding(declared.map(\.member))
    }

    @Test func aPairBecomesOnePropertyAtTheGettersPosition() {
        let collapsed = folded([getter("width", type: "Int", line: 2), setter("width", parameterType: "Int", line: 5)])
        #expect(collapsed.count == 1)
        #expect(collapsed[0].type?.name == "Int")
        #expect(collapsed[0].location?.line == 2)
        #expect(collapsed[0].parameters.isEmpty)
        #expect(!collapsed[0].modifiers.contains(.readonly))
    }

    @Test func declarationOrderDoesNotDecideWhichAccessorWins() {
        let collapsed = folded([
            setter("width", parameterType: "String", line: 2), getter("width", type: "Int", line: 7)
        ])
        #expect(collapsed.count == 1)
        #expect(collapsed[0].type?.name == "Int")
        #expect(collapsed[0].location?.line == 7)
    }

    @Test func anUntypedGetterTakesTheSettersParameterType() {
        let collapsed = folded([getter("width", line: 2), setter("width", parameterType: "Double", line: 5)])
        #expect(collapsed[0].type?.name == "Double")
    }

    @Test func aGetterWithNoSetterBecomesReadonly() {
        let collapsed = folded([getter("width", type: "Int", line: 2)])
        #expect(collapsed.count == 1)
        #expect(collapsed[0].modifiers.contains(.readonly))
    }

    @Test func aPairDropsAReadonlyTheGetterCarried() {
        let collapsed = folded([
            getter("width", type: "Int", line: 2, modifiers: [.readonly]),
            setter("width", parameterType: "Int", line: 5)
        ])
        #expect(!collapsed[0].modifiers.contains(.readonly))
    }

    @Test func aNarrowerSetterIsRecordedAsTheSetAccessLevel() {
        let collapsed = folded([
            getter("width", type: "Int", line: 2, accessLevel: .public),
            setter("width", parameterType: "Int", line: 5, accessLevel: .private)
        ])
        #expect(collapsed[0].setAccessLevel == .private)
    }

    @Test func aSetterWithoutParametersIsStillASetter() {
        var parameterless = setter("width", line: 5).member
        parameterless.parameters = []
        let collapsed = folded([getter("width", type: "Int", line: 2), Declared(member: parameterless, role: .setter)])
        #expect(collapsed.count == 1)
        #expect(!collapsed[0].modifiers.contains(.readonly))
    }

    @Test func aStaticAndAnInstanceAccessorOfOneNameStayApart() {
        let collapsed = folded([
            getter("shared", type: "Int", line: 2, modifiers: [.static]),
            getter("shared", type: "String", line: 4)
        ])
        #expect(collapsed.count == 2)
        #expect(collapsed.map(\.type?.name) == ["Int", "String"])
    }

    @Test func theFoldedComplexityCountsTheBasePathOnce() {
        var getMember = getter("width", type: "Int", line: 2).member
        getMember.cyclomaticComplexity = 2
        var setMember = setter("width", parameterType: "Int", line: 5).member
        setMember.cyclomaticComplexity = 2
        let collapsed = folded([Declared(member: getMember, role: .getter), Declared(member: setMember, role: .setter)])
        #expect(collapsed[0].cyclomaticComplexity == 3)
    }

    @Test func theSettersAnnotationsAndModifiersAreKept() {
        var setMember = setter("width", parameterType: "Int", line: 5, modifiers: [.override]).member
        setMember.annotations = [Annotation(name: "Input")]
        var getMember = getter("width", type: "Int", line: 2).member
        getMember.annotations = [Annotation(name: "property")]
        let collapsed = folded([Declared(member: getMember, role: .getter), Declared(member: setMember, role: .setter)])
        #expect(collapsed[0].annotations == [Annotation(name: "property"), Annotation(name: "Input")])
        #expect(collapsed[0].modifiers.contains(.override))
    }

    @Test func aDeleterFoldsInWithoutMakingThePropertySettable() {
        var deleter = getter("width", line: 9).member
        deleter.referencedTypeNames = ["Handle"]
        let collapsed = folded([getter("width", type: "Int", line: 2), Declared(member: deleter, role: .deleter)])
        #expect(collapsed.count == 1)
        #expect(collapsed[0].modifiers.contains(.readonly))
        #expect(collapsed[0].referencedTypeNames == ["Handle"])
    }

    @Test func membersWithoutARolePassThroughUntouched() {
        let stored = Member(name: "count", kind: .property, accessLevel: .public, type: TypeReference(name: "Int"))
        let method = Member(name: "width", kind: .method, accessLevel: .public)
        let computed = Member(name: "cached", kind: .property, accessLevel: .public, isComputed: true)
        #expect(folded([plain(stored), plain(method), plain(computed)]) == [stored, method, computed])
    }

    @Test func aMethodOfTheSameNameIsNotFoldedIn() {
        let method = Member(name: "width", kind: .method, accessLevel: .public)
        let collapsed = folded([getter("width", type: "Int", line: 2), plain(method)])
        #expect(collapsed.count == 2)
        #expect(collapsed.filter { $0.kind == .method }.count == 1)
    }

    @Test func twoDistinctAccessorPropertiesStayDistinct() {
        let collapsed = folded([
            getter("width", type: "Int", line: 2),
            setter("width", parameterType: "Int", line: 4),
            getter("height", type: "Int", line: 6)
        ])
        #expect(collapsed.map(\.name) == ["width", "height"])
        #expect(collapsed[1].modifiers.contains(.readonly))
    }
}
