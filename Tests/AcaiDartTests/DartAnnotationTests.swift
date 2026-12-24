import Testing
@testable import AcaiCore
@testable import AcaiDart

@Suite("Dart: Annotation Tests")
struct DartAnnotationTests {
    let parser = DartCodeParser()

    @Test func typeAndMemberAnnotations() {
        let source = """
        @deprecated
        @Deprecated('use Bar')
        class Foo extends Base {
            @override
            String name = "x";

            @pragma('vm:prefer-inline')
            void doThing() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Foo.dart")
        let foo = artifact.types.first { $0.name == "Foo" }
        #expect(foo?.annotations == [
            Annotation(name: "deprecated"), Annotation(name: "Deprecated", arguments: "'use Bar'")
        ])

        let name = foo?.members.first { $0.name == "name" }
        #expect(name?.annotations == [Annotation(name: "override")])

        let doThing = foo?.members.first { $0.name == "doThing" }
        #expect(doThing?.annotations == [Annotation(name: "pragma", arguments: "'vm:prefer-inline'")])
    }

    @Test func unannotatedMembersStayEmpty() {
        let source = """
        class Plain {
            int count = 0;
            void go() {}
        }
        """
        let artifact = parser.parse(source: source, fileName: "Plain.dart")
        let plain = artifact.types.first { $0.name == "Plain" }
        #expect(plain?.annotations.isEmpty == true)
        #expect(plain?.members.allSatisfy { $0.annotations.isEmpty } == true)
    }

    @Test func enumAnnotations() {
        let source = """
        @deprecated
        enum Color {
            red, green, blue;

            @override
            String toString() => 'color';
        }
        """
        let artifact = parser.parse(source: source, fileName: "Color.dart")
        let color = artifact.types.first { $0.name == "Color" }
        #expect(color?.annotations == [Annotation(name: "deprecated")])
        let toString = color?.members.first { $0.name == "toString" }
        #expect(toString?.annotations == [Annotation(name: "override")])
    }

    @Test func genericAnnotationKeepsItsNameApartFromTypeArguments() throws {
        let source = """
        @Converter<Bar>(strict: true)
        @meta.immutable
        class Foo {}
        """
        let foo = try #require(parser.parse(source: source, fileName: "Foo.dart").types.first)
        #expect(foo.annotations == [
            Annotation(name: "Converter", arguments: "strict: true"), Annotation(name: "immutable")
        ])
    }
}
