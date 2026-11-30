import Testing
@testable import AcaiDiagram
@testable import AcaiCore

@Suite("Sequence Diagram Generation")
struct SequenceDiagramTests {

    // MARK: - Fixtures

    private func method(_ name: String, calls: [CallSite] = []) -> Member {
        Member(name: name, kind: .method, accessLevel: .internal, callSites: calls)
    }

    private func type(_ name: String, kind: TypeKind = .class, accessLevel: AccessLevel = .internal,
                      members: [Member]) -> TypeDeclaration {
        TypeDeclaration(id: name, name: name, qualifiedName: name, kind: kind, accessLevel: accessLevel,
                        members: members)
    }

    private func artifact(types: [TypeDeclaration], relationships: [Relationship] = []) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Test.swift"]),
            types: types,
            relationships: relationships
        )
    }

    // MARK: - Basic call

    @Test func tracesSingleCrossTypeCall() {
        let art = artifact(types: [
            type("LoginService", members: [
                method("login", calls: [CallSite(receiver: .type("AuthService"), methodName: "authenticate")])
            ]),
            type("AuthService", members: [method("authenticate")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("LoginService", "login")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["LoginService", "AuthService"])
        #expect(diagram.messages.count == 2)
        let call = diagram.messages[0]
        #expect(call.from == "LoginService")
        #expect(call.to == "AuthService")
        #expect(call.label == "authenticate")
        #expect(call.kind == .synchronous)
        let ret = diagram.messages[1]
        #expect(ret.from == "AuthService")
        #expect(ret.to == "LoginService")
        #expect(ret.kind == .return)
        #expect(diagram.messages.map(\.order) == [0, 1])
    }

    @Test func participantIDsMatchMessageEndpointsForNamespacedTypes() {
        // Kotlin/Java give types a qualified `id` (e.g. "shop.Checkout") distinct from the simple
        // name; participants must key on the simple name the messages use, or every message ends up
        // orphaned.
        let checkout = TypeDeclaration(
            id: "shop.Checkout", name: "Checkout", qualifiedName: "shop.Checkout", kind: .class,
            accessLevel: .public,
            members: [method("placeOrder", calls: [CallSite(receiver: .type("PaymentService"), methodName: "charge")])]
        )
        let service = TypeDeclaration(
            id: "shop.PaymentService", name: "PaymentService", qualifiedName: "shop.PaymentService",
            kind: .class, accessLevel: .public, members: [method("charge")]
        )
        let diagram = SequenceDiagramBuilder(entryPoint: ("Checkout", "placeOrder"))
            .build(from: artifact(types: [checkout, service]))

        let participantIDs = Set(diagram.participants.map(\.id))
        #expect(participantIDs == ["Checkout", "PaymentService"])
        #expect(!diagram.messages.isEmpty)
        for message in diagram.messages {
            #expect(participantIDs.contains(message.from), "orphaned message.from: \(message.from)")
            #expect(participantIDs.contains(message.to), "orphaned message.to: \(message.to)")
        }
    }

    @Test func messagesPreserveCallOrder() {
        let art = artifact(types: [
            type("Controller", members: [
                method("handle", calls: [
                    CallSite(receiver: .type("Validator"), methodName: "validate"),
                    CallSite(receiver: .type("Store"), methodName: "persist")
                ])
            ]),
            type("Validator", members: [method("validate")]),
            type("Store", members: [method("persist")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Controller", "handle")).build(from: art)

        let outbound = diagram.messages.filter { $0.kind == .synchronous }.map(\.label)
        #expect(outbound == ["validate", "persist"])
        #expect(diagram.messages.map(\.order) == Array(0..<diagram.messages.count))
        #expect(diagram.participants.map(\.name) == ["Controller", "Validator", "Store"])
    }

    // MARK: - Self calls

    @Test func selfCallStaysOnSameLifeline() {
        // A call with no resolvable receiver is treated as a self-message.
        let art = artifact(types: [
            type("Worker", members: [
                method("run", calls: [CallSite(receiver: .selfDispatch, methodName: "step")]),
                method("step")
            ])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Worker", "run")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Worker"])
        let call = diagram.messages.first { $0.kind == .synchronous }
        #expect(call?.from == "Worker")
        #expect(call?.to == "Worker")
        #expect(call?.label == "step")
    }

    // MARK: - Free (top-level) functions

    private func artifact(
        types: [TypeDeclaration], freeFunctions: [Member]
    ) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["Test.swift"]),
            types: types,
            freestandingFunctions: freeFunctions
        )
    }

    /// The display name of the participant a message endpoint id refers to (ids are namespaced for
    /// free functions, so message endpoints are checked through this rather than against raw names).
    private func participantName(_ id: String?, in diagram: SequenceDiagram) -> String? {
        guard let id else { return nil }
        return diagram.participants.first { $0.id == id }?.name
    }

    @Test func freeFunctionEntryPoint() {
        // An empty type name selects a top-level function as the entry point.
        let art = artifact(
            types: [type("Service", members: [method("run")])],
            freeFunctions: [method("main", calls: [CallSite(receiver: .type("Service"), methodName: "run")])]
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("", "main")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["main", "Service"])
        #expect(diagram.participants.first?.kind == .control)
        let call = diagram.messages.first { $0.kind == .synchronous }
        #expect(participantName(call?.from, in: diagram) == "main")
        #expect(participantName(call?.to, in: diagram) == "Service")
        #expect(call?.label == "run")
    }

    @Test func callToFreeFunctionBecomesDistinctParticipant() {
        let art = artifact(
            types: [type("Worker", members: [
                method("run", calls: [CallSite(receiver: .free, methodName: "log")])
            ])],
            freeFunctions: [method("log")]
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("Worker", "run")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Worker", "log"])
        let call = diagram.messages.first { $0.kind == .synchronous }
        #expect(participantName(call?.from, in: diagram) == "Worker")
        #expect(participantName(call?.to, in: diagram) == "log")
        #expect(call?.label == "log")
    }

    @Test func freeFunctionCallsFreeFunction() {
        let art = artifact(
            types: [],
            freeFunctions: [
                method("main", calls: [CallSite(receiver: .free, methodName: "helper")]),
                method("helper")
            ]
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("", "main")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["main", "helper"])
        #expect(diagram.messages.contains { msg in
            msg.kind == .synchronous
                && participantName(msg.from, in: diagram) == "main"
                && participantName(msg.to, in: diagram) == "helper"
        })
    }

    @Test func typeAndFreeFunctionOfSameNameDoNotCollide() {
        // A type `Logger` and a free function `Logger` (possible across merged files/languages) must
        // stay distinct participants — the namespaced free-function id keeps one from overwriting the
        // other and prevents the free-function call from being mis-routed to the type.
        let art = artifact(
            types: [
                type("Caller", members: [method("run", calls: [
                    CallSite(receiver: .type("Logger"), methodName: "write"),  // the type
                    CallSite(receiver: .free, methodName: "Logger")       // the free function
                ])]),
                type("Logger", members: [method("write")])
            ],
            freeFunctions: [method("Logger")]
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("Caller", "run")).build(from: art)

        let loggers = diagram.participants.filter { $0.name == "Logger" }
        #expect(loggers.count == 2)
        #expect(Set(loggers.map(\.id)).count == 2)
        let syncs = diagram.messages.filter { $0.kind == .synchronous }
        let writeTarget = syncs.first { $0.label == "write" }?.to
        let loggerCallTarget = syncs.first { $0.label == "Logger" }?.to
        #expect(writeTarget != loggerCallTarget)
        #expect(participantName(writeTarget, in: diagram) == "Logger")
        #expect(participantName(loggerCallTarget, in: diagram) == "Logger")
    }

    @Test func unresolvedImplicitReceiverCallIsDropped() {
        // An implicit-receiver call that matches neither a same-type method nor a free function
        // (a builtin, a local's method, an inherited `self.x()` not in the artifact) is dropped
        // rather than drawn as a dead-end self-message, matching the call graph.
        let art = artifact(
            types: [type("Worker", kind: .class, accessLevel: .public, members: [
                method("run", calls: [CallSite(receiver: .selfDispatch, methodName: "inheritedSetup")])
            ])],
            freeFunctions: []
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("Worker", "run")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Worker"])
        #expect(diagram.messages.isEmpty)
    }

    @Test func sameTypeMethodWinsOverFreeFunctionOfSameName() {
        // `step` is both a Worker method and a free function. The implicit-receiver call must
        // resolve to the same-type method (a self-call), not the free function.
        let art = artifact(
            types: [type("Worker", members: [
                method("run", calls: [CallSite(receiver: .selfDispatch, methodName: "step")]),
                method("step")
            ])],
            freeFunctions: [method("step")]
        )

        let diagram = SequenceDiagramBuilder(entryPoint: ("Worker", "run")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Worker"])
        let call = diagram.messages.first { $0.kind == .synchronous }
        #expect(call?.to == "Worker")
    }

    // MARK: - Depth / recursion

    @Test func maxDepthStopsExpansion() {
        let art = artifact(types: [
            type("A", members: [method("a", calls: [CallSite(receiver: .type("B"), methodName: "b")])]),
            type("B", members: [method("b", calls: [CallSite(receiver: .type("C"), methodName: "c")])]),
            type("C", members: [method("c", calls: [CallSite(receiver: .type("D"), methodName: "d")])]),
            type("D", members: [method("d")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("A", "a"), maxDepth: 2).build(from: art)

        #expect(diagram.participants.map(\.name) == ["A", "B", "C"])
        #expect(!diagram.messages.contains { $0.label == "d" })
    }

    @Test func mutualRecursionTerminates() {
        // A.ping -> B.pong -> A.ping ... must terminate via the visited guard.
        let art = artifact(types: [
            type("A", members: [method("ping", calls: [CallSite(receiver: .type("B"), methodName: "pong")])]),
            type("B", members: [method("pong", calls: [CallSite(receiver: .type("A"), methodName: "ping")])])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("A", "ping"), maxDepth: 50).build(from: art)

        #expect(diagram.participants.map(\.name) == ["A", "B"])
        #expect(diagram.messages.contains { $0.label == "pong" })
    }

    // MARK: - Interface resolution (typeMapping)

    @Test func typeMappingRedirectsAbstractReceiverToConcreteType() {
        let art = artifact(types: [
            type("Service", members: [
                method("run", calls: [CallSite(receiver: .type("RepositoryProtocol"), methodName: "save")])
            ]),
            type("RepositoryProtocol", kind: .protocol, accessLevel: .public, members: [method("save")]),
            type("SQLRepository", members: [
                method("save", calls: [CallSite(receiver: .type("Database"), methodName: "commit")])
            ]),
            type("Database", members: [method("commit")])
        ])

        let unmapped = SequenceDiagramBuilder(entryPoint: ("Service", "run")).build(from: art)
        #expect(unmapped.participants.map(\.name) == ["Service", "RepositoryProtocol"])
        #expect(!unmapped.messages.contains { $0.label == "commit" })

        let mapped = SequenceDiagramBuilder(
            entryPoint: ("Service", "run"),
            typeMapping: ["RepositoryProtocol": "SQLRepository"]
        ).build(from: art)
        #expect(mapped.participants.map(\.name) == ["Service", "SQLRepository", "Database"])
        #expect(mapped.messages.contains { $0.from == "Service" && $0.to == "SQLRepository" && $0.label == "save" })
        #expect(mapped.messages.contains { $0.label == "commit" })
        #expect(!mapped.participants.contains { $0.name == "RepositoryProtocol" })
    }

    // MARK: - Edge cases

    @Test func unknownEntryPointYieldsEmptyDiagram() {
        let art = artifact(types: [type("A", members: [method("a")])])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Nope", "missing")).build(from: art)

        #expect(diagram.participants.isEmpty)
        #expect(diagram.messages.isEmpty)
        #expect(diagram.title == "Nope.missing()")
    }

    @Test func defaultTitleDerivesFromEntryPoint() {
        let art = artifact(types: [type("A", members: [method("a")])])
        let diagram = SequenceDiagramBuilder(entryPoint: ("A", "a")).build(from: art)
        #expect(diagram.title == "A.a()")
    }

    // MARK: - Construction

    /// A construction is traced to the target's initializer by ``MemberKind``, so a site naming the
    /// type (Java, Dart, C++) still expands the constructor's own body, and the message is labelled
    /// with the constructor the language declares rather than with the type.
    @Test func tracesAConstructionToTheInitializerWhateverTheSiteNames() {
        for siteName in ["Song", "init", "__init__", "constructor"] {
            let art = artifact(types: [
                type("Factory", members: [
                    method("make", calls: [
                        CallSite(receiver: .type("Song"), methodName: siteName, isConstruction: true)
                    ])
                ]),
                type("Song", members: [
                    Member(
                        name: "init", kind: .initializer, accessLevel: .internal,
                        callSites: [CallSite(receiver: .type("Tagger"), methodName: "tag")]),
                    method("play")
                ]),
                type("Tagger", members: [method("tag")])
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
        let art = artifact(types: [
            type("Factory", members: [
                method("make", calls: [CallSite(receiver: .type("Song"), methodName: "Song")])
            ]),
            type("Song", members: [
                Member(
                    name: "init", kind: .initializer, accessLevel: .internal,
                    callSites: [CallSite(receiver: .type("Tagger"), methodName: "tag")])
            ]),
            type("Tagger", members: [method("tag")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Factory", "make")).build(from: art)

        #expect(diagram.participants.map(\.name) == ["Factory", "Song"])
        #expect(diagram.messages.first?.label == "Song")
    }

    /// The same name tie-break as the call graph's: a bare construction must not expand a named
    /// constructor of the same type.
    @Test func aConstructionExpandsTheUnnamedConstructorNotANamedOne() {
        let art = artifact(types: [
            type("Factory", members: [
                method("make", calls: [
                    CallSite(receiver: .type("Song"), methodName: "Song", isConstruction: true)
                ])
            ]),
            // The named constructor is declared first, so picking the type's first initializer
            // rather than the one the site names would expand the wrong body.
            type("Song", members: [
                Member(
                    name: "fromJSON", kind: .initializer, accessLevel: .internal,
                    callSites: [CallSite(receiver: .type("Parser"), methodName: "parse")]),
                Member(
                    name: "Song", kind: .initializer, accessLevel: .internal,
                    callSites: [CallSite(receiver: .type("Tagger"), methodName: "tag")])
            ]),
            type("Tagger", members: [method("tag")]),
            type("Parser", members: [method("parse")])
        ])

        let diagram = SequenceDiagramBuilder(entryPoint: ("Factory", "make")).build(from: art)

        #expect(diagram.messages.first?.label == "Song")
        #expect(diagram.participants.map(\.name) == ["Factory", "Song", "Tagger"])
    }
}
