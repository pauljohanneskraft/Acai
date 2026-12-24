import Testing
@testable import AcaiSwift
@testable import AcaiCore

@Suite("Swift: Attribute Tests")
struct SwiftAttributeTests {
    let parser = SwiftCodeParser()

    @Test func attributeKeepsItsNameApartFromGenericAndCallArguments() throws {
        let source = """
        @Wrapper<Int>
        @available(iOS 15, *)
        struct Box {}
        """
        let box = try #require(parser.parse(source: source, fileName: "Box.swift").types.first)
        #expect(box.annotations == [
            Annotation(name: "Wrapper"), Annotation(name: "available", arguments: "iOS 15, *")
        ])
    }
}
