import Testing
import AcaiCore

@Suite("Core: Annotation")
struct AnnotationTests {

    @Test("`matchKey` ignores the case the source wrote, and the arguments entirely")
    func matchKeyIsTheLowercasedName() {
        #expect(Annotation(name: "Override").matchKey == "override")
        #expect(Annotation(name: "override").matchKey == "override")
        #expect(Annotation(name: "Deprecated", arguments: "'use Bar'").matchKey == "deprecated")
    }
}
