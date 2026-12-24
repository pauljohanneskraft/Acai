import Testing
@testable import AcaiJS
@testable import AcaiCore

@Suite("JS: Decorator Tests")
struct JSDecoratorTests {
    let parser = JSCodeParser(isTypeScript: true)

    @Test func decoratorKeepsItsNameApartFromItsArgumentsAndQualifier() throws {
        let source = """
        @Component({selector: 'app'})
        @core.Injectable()
        class Widget {}
        """
        let widget = try #require(parser.parse(source: source, fileName: "widget.ts").types.first)
        #expect(widget.annotations == [
            Annotation(name: "Component", arguments: "{selector: 'app'}"), Annotation(name: "Injectable")
        ])
    }
}
