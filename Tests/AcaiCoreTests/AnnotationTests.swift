import Testing
import AcaiCore

@Suite("Core: Annotation")
struct AnnotationTests {

    @Test(
        "Each language's spelling reduces to the same bare name",
        arguments: [
            ("@Entity", "Entity", String?.none),
            ("@Entity(name = \"x\")", "Entity", "name = \"x\""),
            ("@JsonKey(name: 'id')", "JsonKey", "name: 'id'"),
            ("dataclass", "dataclass", nil),
            ("@jakarta.persistence.Table(name = \"users\")", "Table", "name = \"users\""),
            ("@Component({selector: 'app'})", "Component", "{selector: 'app'}"),
            ("@available(iOS 15, *)", "available", "iOS 15, *")
        ])
    func sourceSpellingReducesToNameAndArguments(source: String, name: String, arguments: String?) {
        let annotation = Annotation(source: source)
        #expect(annotation.name == name)
        #expect(annotation.arguments == arguments)
    }

    @Test("Surrounding whitespace and newlines are not part of the name")
    func surroundingWhitespaceIsTrimmed() {
        #expect(Annotation(source: "\n  @Override  ") == Annotation(name: "Override"))
        #expect(Annotation(source: "@Table ( name = \"users\" )")
            == Annotation(name: "Table", arguments: "name = \"users\""))
    }

    @Test("An empty argument list is stored as none, so `@Table()` and `@Table` agree")
    func anEmptyArgumentListIsStoredAsNone() {
        #expect(Annotation(source: "@Table()").arguments == nil)
        #expect(Annotation(source: "@Table()") == Annotation(source: "@Table"))
    }

    @Test("An unterminated argument list still yields a usable name")
    func anUnterminatedArgumentListStillYieldsAName() {
        let annotation = Annotation(source: "@Table(name = \"users\"")
        #expect(annotation.name == "Table")
        #expect(annotation.arguments == "name = \"users\"")
    }

    @Test("`matchKey` ignores the case the source wrote, and the arguments entirely")
    func matchKeyIsTheLowercasedName() {
        #expect(Annotation(source: "@Override").matchKey == "override")
        #expect(Annotation(source: "@override").matchKey == "override")
        #expect(Annotation(source: "@Deprecated('use Bar')").matchKey == "deprecated")
    }

    @Test("Arguments are kept rather than discarded, so a marker's detail survives the model")
    func argumentDetailSurvives() throws {
        let annotation = Annotation(source: "@Deprecated('use Bar')")
        #expect(try #require(annotation.arguments) == "'use Bar'")
    }
}
