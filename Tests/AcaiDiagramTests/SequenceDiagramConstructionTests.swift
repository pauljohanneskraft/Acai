import Testing
@testable import AcaiDiagram
@testable import AcaiCore

@Suite("Sequence Diagram Construction")
struct SequenceDiagramConstructionTests {

    private let fixture = SequenceDiagramFixture()

    /// A construction is traced to the target's initializer by kind, and labelled with the
    /// constructor the language declares rather than with the type.
    @Test func tracesAConstructionToTheInitializerWhateverTheSiteNames() {
        for siteName in ["Song", "init", "__init__", "constructor"] {
            let art = fixture.artifact(types: [
                fixture.type("Factory", members: [
                    fixture.method("make", calls: [
                        CallSite(receiver: .type("Song"), methodName: siteName, isConstruction: true)
                    ])
                ]),
                fixture.type("Song", members: [
                    fixture.initializer(
                        "init", calls: [CallSite(receiver: .type("Tagger"), methodName: "tag")]),
                    fixture.method("play")
                ]),
                fixture.type("Tagger", members: [fixture.method("tag")])
            ])

            let diagram = SequenceDiagramBuilder(entryPoint: ("Factory", "make")).build(from: art)

            #expect(diagram.messages.first?.label == "init", "\(siteName) was labelled wrongly")
            #expect(
                diagram.participants.map(\.name) == ["Factory", "Song", "Tagger"],
                "\(siteName) did not expand the initializer's body")
        }
    }

    /// Resolution by kind is confined to constructions: an ordinary call naming the type matches no
    /// member, so the participant appears without its body being expanded.
    @Test func anOrdinaryCallNamingTheTypeDoesNotExpandItsInitializer() {
        let art = fixture.artifact(types: [
            fixture.type("Factory", members: [
                fixture.method("make", calls: [CallSite(receiver: .type("Song"), methodName: "Song")])
            ]),
            fixture.type("Song", members: [
                fixture.initializer("init", calls: [CallSite(receiver: .type("Tagger"), methodName: "tag")])
            ]),
            fixture.type("Tagger", members: [fixture.method("tag")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Factory", "make")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Factory", "Song"])
        #expect(diagram.messages.first?.label == "Song")
    }

    /// The same name tie-break as the call graph's: a bare construction must not expand a named
    /// constructor of the same type.
    @Test func aConstructionExpandsTheUnnamedConstructorNotANamedOne() {
        let art = fixture.artifact(types: [
            fixture.type("Factory", members: [
                fixture.method("make", calls: [
                    CallSite(receiver: .type("Song"), methodName: "Song", isConstruction: true)
                ])
            ]),
            // The named constructor is declared first, so picking the type's first initializer
            // rather than the one the site names would expand the wrong body.
            fixture.type("Song", members: [
                fixture.initializer(
                    "fromJSON", calls: [CallSite(receiver: .type("Parser"), methodName: "parse")]),
                fixture.initializer(
                    "Song", calls: [CallSite(receiver: .type("Tagger"), methodName: "tag")])
            ]),
            fixture.type("Tagger", members: [fixture.method("tag")]),
            fixture.type("Parser", members: [fixture.method("parse")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Factory", "make")).build(from: art)

        #expect(diagram.messages.first?.label == "Song")
        #expect(diagram.participants.map(\.name) == ["Factory", "Song", "Tagger"])
    }
}
