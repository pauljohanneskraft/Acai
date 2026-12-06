import Testing
@testable import AcaiCore
@testable import AcaiDart

@Suite("Dart: Body Type References")
struct DartBodyReferenceTests {
    @Test func capturesConstructionInMethodBody() {
        let source = """
        class Widget {}
        class Factory {
          void build() { var w = Widget(); }
        }
        """
        let artifact = DartCodeParser().parse(source: source, fileName: "factory.dart")
        let build = artifact.types.first { $0.name == "Factory" }?.members.first { $0.name == "build" }
        #expect(build?.referencedTypeNames.contains("Widget") == true)
    }

    @Test("An untyped field's reads are captured, not only a typed field's")
    func capturesReadsOfUntypedFields() {
        let source = """
        class Counter {
          var tally = 0;
          int typed = 0;

          void bump() {
            tally = tally + 1;
            typed = typed + 1;
          }
        }
        """
        let artifact = DartCodeParser().parse(source: source, fileName: "counter.dart")
        let bump = artifact.types.first { $0.name == "Counter" }?.members.first { $0.name == "bump" }
        #expect(Set(bump?.fieldReads.map(\.name) ?? []) == ["tally", "typed"])
    }
}

