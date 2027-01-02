import AcaiCore
import Testing
@testable import AcaiTreeSitter

private struct WalkerCallSyntax: CallSiteSyntax {
    let context: SourceFileContext
    let callNodeTypes: Set<String>? = ["method_invocation"]
    let localBindingNodeTypes: Set<String> = ["local_variable_declaration"]

    func resolveCallSite(_ node: Node, scope: CallSiteScope) -> CallSite? {
        guard let name = node.child(byFieldName: "name"), let object = node.child(byFieldName: "object") else {
            return nil
        }
        return scope.resolvedCallSite(
            receiverName: object.text(in: context), methodName: name.text(in: context), location: nil)
    }

    func localBinding(at node: Node, scope: CallSiteScope) -> (name: String, type: String)? {
        guard let type = node.child(byFieldName: "type"),
              let name = node.child(byFieldName: "declarator")?.child(byFieldName: "name")
        else { return nil }
        let typeName = type.text(in: context)
        return (name.text(in: context), typeName == "var" ? "" : typeName)
    }
}

private struct WalkerAssignmentSyntax: AssignmentSyntax {
    let context: SourceFileContext
    let assignmentNodeTypes: Set<String> = ["assignment_expression"]

    func resolveAssignment(_ node: Node) -> VariableAssignment? {
        guard let left = node.child(byFieldName: "left"), let right = node.child(byFieldName: "right") else {
            return nil
        }
        return VariableAssignment(
            targetName: left.text(in: context), targetReceiver: nil, op: .assign,
            value: .init(kind: .expression, text: right.text(in: context)), location: nil)
    }
}

@Suite("Body walker")
struct BodyWalkerTests {
    private let source = """
    class Service {
        void run(int key) {
            helper.early();
            Helper helper = make();
            if (count > 0) { total = other.count; }
            switch (key) { case 1: this.total = count; break; default: break; }
        }
    }
    """

    private let scope = CallSiteScope(knownPropertyNames: ["count", "total"])

    private func walker(in context: SourceFileContext) -> BodyWalker {
        BodyWalker(
            context: context, callSites: WalkerCallSyntax(context: context),
            assignments: WalkerAssignmentSyntax(context: context), identifierTypes: ["identifier"],
            branches: BranchNodeTypes(
                decisions: ["if_statement", "switch_label"], fallbackMarkers: ["switch_label": ["default"]]))
    }

    private func facts(in fixture: JavaFixture) throws -> BodyFacts {
        walker(in: fixture.context).facts(in: try #require(fixture.methodBody("run")), scope: scope)
    }

    @Test func oneWalkGathersEveryFact() throws {
        let facts = try facts(in: try #require(JavaFixture(source)))
        #expect(facts.assignments.map(\.targetName) == ["total", "this.total"])
        #expect(facts.assignments.map(\.value.text) == ["other.count", "count"])
        #expect(facts.fieldReads.map(\.name) == ["count", "total", "total", "count"])
        #expect(facts.fieldReads.map(\.location?.line) == [5, 5, 6, 6])
        #expect(facts.referencedTypeNames == ["Helper", "count", "early", "helper", "key", "make", "other", "total"])
        #expect(facts.cyclomaticComplexity == 3)
    }

    @Test func aLocalTypesACallBeforeItsDeclaration() throws {
        let facts = try facts(in: try #require(JavaFixture(source)))
        #expect(facts.callSites.map(\.methodName) == ["early"])
        #expect(facts.callSites.map(\.receiver) == [.type("Helper")])
    }

    @Test(arguments: [
        ("{ First helper = a(); } { Second helper = b(); } helper.go();", "Second"),
        ("var helper = a(); helper.go();", "Known")
    ])
    func theLastLocalWithATypeNamesTheReceiver(statements: String, type: String) throws {
        let fixture = try #require(JavaFixture("class Service { void run() { \(statements) } }"))
        let scope = CallSiteScope(knownProperties: ["helper": "Known"])
        let facts = walker(in: fixture.context).facts(in: try #require(fixture.methodBody("run")), scope: scope)
        #expect(facts.callSites.map(\.receiver) == [.type(type)])
    }

    @Test func aMissingBodyHasNoFacts() throws {
        let fixture = try #require(JavaFixture(source))
        let facts = walker(in: fixture.context).facts(in: nil, scope: scope)
        #expect(facts.cyclomaticComplexity == nil)
        #expect(facts.callSites.isEmpty && facts.referencedTypeNames.isEmpty)
    }

    @Test func everyNodeIsVisitedOnceAndNoChildArrayIsBuilt() throws {
        let fixture = try #require(JavaFixture(source))
        let body = try #require(fixture.methodBody("run"))
        let subtree = TreeWalkCounters()
        TreeWalkCounters.$current.withValue(subtree) { body.walkPreorder { _ in } }
        try #require(subtree.nodeVisits.count > 60)

        let counters = TreeWalkCounters()
        _ = TreeWalkCounters.$current.withValue(counters) {
            walker(in: fixture.context).facts(in: body, scope: scope)
        }
        #expect([counters.nodeVisits.count, counters.childArrays.count] == [subtree.nodeVisits.count, 0])
    }

    @Test func aDeeplyNestedBodyFitsASmallStack() async throws {
        let nested = String(repeating: "(", count: 5_000) + "count" + String(repeating: ")", count: 5_000)
        let source = "class Deep { void run() { int value = \(nested); } }"
        let scope = scope
        let reads = await LargeStackRunner(stackSize: 512 * 1024).run {
            JavaFixture(source).map { fixture in
                walker(in: fixture.context).facts(in: fixture.methodBody("run"), scope: scope).fieldReads.map(\.name)
            }
        }
        #expect(reads == ["count"])
    }

    @Test func textOutsideAsciiKeepsItsPlace() throws {
        let fixture = try #require(JavaFixture("""
        class Service { void run() { String größe = "é😀"; total = größe; } }
        """))
        #expect(try facts(in: fixture).referencedTypeNames == ["String", "größe", "total"])
        #expect(fixture.firstNode(ofType: "string_literal")?.text(in: fixture.context) == "\"é😀\"")
    }

    @Test func textOutsideTheSourceIsEmpty() throws {
        let fixture = try #require(JavaFixture(source))
        let shorter = SourceFileContext(source: "class", fileName: "Fixture.java")
        #expect(fixture.methodBody("run")?.text(in: shorter).isEmpty == true)
    }
}
