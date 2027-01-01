import Testing
import AcaiCore
import AcaiRender
@testable import AcaiApp

@Suite("FreeformDiagram Member display item")
struct FreeformDiagramMemberDisplayItemTests {
    @Test("displayItem prefixes displayString with the UML access symbol and carries the row flags")
    func displayItemPrefixesAccessSymbolAndCarriesFlags() {
        var member = FreeformDiagram.Node.Member(name: "count", type: "Int")
        member.accessLevel = .private
        member.isStatic = true
        member.isAbstract = true

        let item = member.displayItem

        #expect(item.id == member.id.uuidString)
        #expect(item.text == "- count: Int")
        #expect(item.isStatic)
        #expect(item.isAbstract)
        #expect(item.accessLevel == .private)
    }
}
