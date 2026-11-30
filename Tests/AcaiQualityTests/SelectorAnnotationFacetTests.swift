import Foundation
import Testing
import AcaiCore
@testable import AcaiQuality

@Suite("Quality: Selector annotation facet")
struct SelectorAnnotationFacetTests {

    private func type(_ name: String, annotations: [Annotation]) -> TypeDeclaration {
        TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: .class, accessLevel: .internal,
            annotations: annotations,
            location: SourceLocation(filePath: "Sources/App/\(name).swift", line: 1, column: 1))
    }

    private func subjects(matching annotation: String, in types: [TypeDeclaration]) -> [String] {
        let artifact = CodeArtifact(metadata: .init(sourceLanguage: .swift), types: types).enriched()
        let graph = GraphView(artifact: artifact, languageResolver: LanguageConfigurationResolver(single: .test))
        let selector = Selector(annotation: annotation)
        return graph.nodes.filter(selector.matches).map(\GraphView.Node.id).sorted()
    }

    /// Java writes `@Entity(name = "x")`, Dart `@Entity('x')`, Python a bare `entity` — one selector
    /// has to reach all of them, which is the whole point of storing the bare name.
    @Test("One selector reaches the same marker whatever spelling the source used")
    func oneSelectorReachesEverySourceSpelling() {
        let types = [
            type("Java", annotations: [Annotation(source: "@Entity(name = \"x\")")]),
            type("Dart", annotations: [Annotation(source: "@Entity('x')")]),
            type("Python", annotations: [Annotation(source: "entity")]),
            type("Qualified", annotations: [Annotation(source: "@jakarta.persistence.Entity")]),
            type("Other", annotations: [Annotation(source: "@Repository")])
        ]
        #expect(subjects(matching: "Entity", in: types) == ["Dart", "Java", "Python", "Qualified"])
    }

    @Test("The facet is case-insensitive, so a rules file may write the marker either way")
    func theFacetIsCaseInsensitive() {
        let types = [type("Repo", annotations: [Annotation(name: "Repository")])]
        #expect(subjects(matching: "repository", in: types) == ["Repo"])
        #expect(subjects(matching: "REPOSITORY", in: types) == ["Repo"])
    }

    @Test("A marker the type does not carry selects nothing")
    func anAbsentMarkerSelectsNothing() {
        let types = [type("Repo", annotations: [Annotation(name: "Repository")])]
        #expect(subjects(matching: "Entity", in: types).isEmpty)
    }

    @Test("The facet names the marker, not its argument text")
    func argumentTextIsNotMatched() {
        let types = [type("Java", annotations: [Annotation(source: "@Entity(name = \"users\")")])]
        #expect(subjects(matching: "users", in: types).isEmpty)
        #expect(subjects(matching: "Entity", in: types) == ["Java"])
    }
}
