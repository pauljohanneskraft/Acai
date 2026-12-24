import AcaiCore
import Testing
@testable import AcaiTreeSitter

@Suite("Type Body Context")
struct TypeBodyContextTests {

    private func property(_ name: String, type: String?) -> Member {
        Member(name: name, kind: .property, accessLevel: .private, type: type.map { TypeReference(name: $0) })
    }

    private func method(_ name: String, returns type: String?) -> Member {
        Member(name: name, kind: .method, accessLevel: .public, type: type.map { TypeReference(name: $0) })
    }

    // MARK: - Call Site Scope

    @Test("A typed property reaches the scope by name and type, an untyped one by name only")
    func scopeCarriesTypedAndUntypedProperties() {
        let context = TypeBodyContext(members: [
            property("cache", type: "Cache"),
            property("tally", type: nil)
        ])
        let scope = context.callSiteScope(knownTypeNames: ["Cache"])

        #expect(scope.knownProperties == ["cache": "Cache"])
        #expect(scope.knownPropertyNames == ["cache", "tally"])
        #expect(scope.knownTypeNames == ["Cache"])
    }

    @Test("An unambiguous method return type seeds the scope; an overloaded name is dropped")
    func scopeKeepsUnambiguousReturnTypesOnly() {
        let context = TypeBodyContext(members: [
            method("make", returns: "Widget"),
            method("pick", returns: "Red"),
            method("pick", returns: "Blue")
        ])
        let scope = context.callSiteScope(knownTypeNames: [])

        #expect(scope.knownMethodReturnTypes == ["make": "Widget"])
    }

    // MARK: - Documentation

    @Test("One body child's prose documents every declaration that child produced")
    func proseSpreadsAcrossEverythingTheChildAdded() {
        var context = TypeBodyContext()
        let mark = context.mark
        context.members += [property("x", type: "Int"), property("y", type: "Int")]
        context.nestedTypes.append(
            TypeDeclaration(
                id: "Inner", name: "Inner", qualifiedName: "Inner", kind: .class, accessLevel: .internal))
        context.enumCases.append(EnumCase(name: "north"))
        context.attachDocumentation(since: mark) { "The coordinates." }

        #expect(context.members.map(\.documentation) == ["The coordinates.", "The coordinates."])
        #expect(context.nestedTypes.map(\.documentation) == ["The coordinates."])
        #expect(context.enumCases.map(\.documentation) == ["The coordinates."])
    }

    @Test("Declarations added before the mark keep their own documentation")
    func earlierDeclarationsAreLeftAlone() {
        var context = TypeBodyContext(members: [property("first", type: "Int")])
        context.members[0].documentation = "The first one."
        let mark = context.mark
        context.members.append(property("second", type: "Int"))
        context.attachDocumentation(since: mark) { "The second one." }

        #expect(context.members.map(\.documentation) == ["The first one.", "The second one."])
    }

    @Test("A declaration that documented itself keeps that, as the more specific answer")
    func ownDocumentationWins() {
        var context = TypeBodyContext()
        let mark = context.mark
        var member = property("x", type: "Int")
        member.documentation = "Its own."
        context.members.append(member)
        context.attachDocumentation(since: mark) { "The body child's." }

        #expect(context.members[0].documentation == "Its own.")
    }

    @Test("Prose is not even read when the body child produced nothing")
    func proseIsUnreadWhenNothingWasAdded() {
        var context = TypeBodyContext(members: [property("x", type: "Int")])
        var reads = 0
        context.attachDocumentation(since: context.mark) {
            reads += 1
            return "Unused."
        }

        #expect(reads == 0)
        #expect(context.members[0].documentation == nil)
    }

    @Test("A child that added something but carries no prose leaves the declarations undocumented")
    func noProseLeavesDeclarationsUndocumented() {
        var context = TypeBodyContext()
        let mark = context.mark
        context.members.append(property("x", type: "Int"))
        context.attachDocumentation(since: mark) { nil }

        #expect(context.members[0].documentation == nil)
    }
}
