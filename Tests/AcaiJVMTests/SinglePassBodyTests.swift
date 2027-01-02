import AcaiCore
import AcaiTreeSitter
import Testing
@testable import AcaiJVM

@Suite("JVM single-pass bodies")
struct SinglePassBodyTests {

    private func nodeVisits(parsing source: String, with parser: some CodeParser) -> Int {
        let counters = TreeWalkCounters()
        let artifact = TreeWalkCounters.$current.withValue(counters) { parser.parse(source: source, fileName: "F") }
        #expect(artifact.metadata.parseDiagnostics.isEmpty)
        return counters.nodeVisits.count
    }

    /// What one more `statement` in each member costs, which leaves out everything that isn't a body.
    private func visitsPerStatement(
        _ statement: String, in members: [String], with parser: some CodeParser
    ) -> [Int] {
        members.map { member in
            let visits = [1, 2].map { count in
                let body = member.replacing("#", with: String(repeating: statement, count: count))
                return nodeVisits(parsing: "class C {\n\(body)\n}\n", with: parser)
            }
            return visits[1] - visits[0]
        }
    }

    /// `a(b);` is 8 nodes: the statement, the call, its name, the list, the argument, both brackets and the `;`.
    @Test func javaWalksABodyOnce() {
        let visits = visitsPerStatement(
            "a(b);", in: ["void run() { # }", "C() { # }", "{ # }", "Runnable r = () -> { # };"],
            with: JavaCodeParser())
        let passes = ["type names", "enum constants", "body"].count
        #expect(visits == Array(repeating: 8 * passes, count: 4))
    }

    /// `a(b)` is 8 nodes: the call, its name, the suffix, the list, both brackets, the argument and its name.
    @Test func kotlinWalksABodyOnce() {
        let visits = visitsPerStatement(
            "a(b)\n", in: ["fun run() {\n# }", "constructor() {\n# }", "init {\n# }", "val r = {\n# }"],
            with: KotlinCodeParser())
        let passes = ["type names", "body"].count
        #expect(visits == Array(repeating: 8 * passes, count: 4))
    }
}
