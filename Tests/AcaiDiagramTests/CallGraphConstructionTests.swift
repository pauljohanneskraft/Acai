import Foundation
import Testing
@testable import AcaiCore
@testable import AcaiDiagram

@Suite("Call graph constructions")
struct CallGraphConstructionTests {
    private func artifact(constructedMembers: [Member], site: CallSite) -> CodeArtifact {
        CodeArtifact(
            metadata: .init(sourceLanguage: .swift, filePaths: ["A.swift"]),
            types: [
                TypeDeclaration(
                    id: "A", name: "A", qualifiedName: "A", kind: .class, accessLevel: .public,
                    members: [Member(name: "run", kind: .method, accessLevel: .internal, callSites: [site])]
                ),
                TypeDeclaration(
                    id: "B", name: "B", qualifiedName: "B", kind: .struct, accessLevel: .public,
                    members: constructedMembers
                )
            ]
        )
    }

    @Test func constructingATypeWithOnlyAnImplicitInitializerIsResolvedWithoutAnEdge() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [Member(name: "work", kind: .method, accessLevel: .internal)],
            site: CallSite(receiver: .type("B"), methodName: "init", isConstruction: true)))
        #expect(graph.coverage.resolved == 1)
        #expect(graph.coverage.total == 1)
        #expect(graph.edges.isEmpty)
    }

    @Test func constructingThroughADeclaredInitializerIsAnEdge() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [Member(name: "init", kind: .initializer, accessLevel: .internal)],
            site: CallSite(receiver: .type("B"), methodName: "init", isConstruction: true)))
        #expect(graph.coverage.resolved == 1)
        #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.init()", weight: 1)])
    }

    @Test func aConstructionResolvesToTheInitializerWhateverTheSiteNames() {
        for siteName in ["B", "init", "__init__", "constructor"] {
            let graph = CallGraphBuilder().build(from: artifact(
                constructedMembers: [Member(name: "init", kind: .initializer, accessLevel: .internal)],
                site: CallSite(receiver: .type("B"), methodName: siteName, isConstruction: true)))
            #expect(graph.coverage.resolved == 1, "\(siteName) went unresolved")
            #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.init()", weight: 1)])
        }
    }

    @Test func anOrdinaryCallNamingTheTypeDoesNotReachItsInitializer() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [Member(name: "init", kind: .initializer, accessLevel: .internal)],
            site: CallSite(receiver: .type("B"), methodName: "B")))
        #expect(graph.coverage.resolved == 0)
        #expect(graph.edges.isEmpty)
    }

    @Test func aConstructionPicksTheInitializerOverloadMatchingItsArity() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [
                Member(name: "init", kind: .initializer, accessLevel: .internal),
                Member(
                    name: "init", kind: .initializer, accessLevel: .internal,
                    parameters: [Parameter(internalName: "x", type: TypeReference(name: "Int"))])
            ],
            site: CallSite(receiver: .type("B"), methodName: "B", isConstruction: true, arguments: [nil])))
        #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.init(Int)", weight: 1)])
    }

    @Test func anOrdinaryCallToAMissingMemberStaysUnresolved() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [],
            site: CallSite(receiver: .type("B"), methodName: "init")))
        #expect(graph.coverage.resolved == 0)
    }

    @Test func anUnresolvedSpeculativeSiteIsNotCounted() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [],
            site: CallSite(receiver: .type("ThirdPartyJSON"), methodName: "subscript", isSpeculative: true)))
        #expect(graph.coverage.total == 0)
    }

    @Test func aSpeculativeConstructionOfAProjectTypeWithOnlyAnImplicitInitializerIsResolved() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [Member(name: "work", kind: .method, accessLevel: .internal)],
            site: CallSite(receiver: .type("B"), methodName: "B", isConstruction: true, isSpeculative: true)))
        #expect(graph.coverage.resolved == 1)
        #expect(graph.coverage.total == 1)
    }

    @Test func aSpeculativeConstructionOfAnOutsideTypeIsNotCounted() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [],
            site: CallSite(
                receiver: .unresolvedTypeName("Error"), methodName: "constructor",
                isConstruction: true, isSpeculative: true)))
        #expect(graph.coverage.total == 0)
    }

    @Test func aResolvedSpeculativeSiteIsAnEdge() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [Member(name: "subscript", kind: .subscript, accessLevel: .internal)],
            site: CallSite(receiver: .type("B"), methodName: "subscript", isSpeculative: true)))
        #expect(graph.coverage.resolved == 1)
        #expect(graph.coverage.total == 1)
        #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.subscript()", weight: 1)])
    }

    @Test func theConstructionMarkerIsEncodedOnlyWhenSet() throws {
        let construction = CallSite(receiver: .type("B"), methodName: "init", isConstruction: true)
        let call = CallSite(receiver: .type("B"), methodName: "work")
        let encoder = JSONEncoder()
        #expect(try JSONDecoder().decode(CallSite.self, from: encoder.encode(construction)) == construction)
        #expect(try JSONDecoder().decode(CallSite.self, from: encoder.encode(call)) == call)
        let encodedCall = try #require(String(bytes: encoder.encode(call), encoding: .utf8))
        #expect(!encodedCall.contains("isConstruction"))
    }

    @Test func aConstructionDoesNotReachANamedConstructorOfTheSameType() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [
                Member(name: "B", kind: .initializer, accessLevel: .internal),
                Member(name: "named", kind: .initializer, accessLevel: .internal)
            ],
            site: CallSite(receiver: .type("B"), methodName: "B", isConstruction: true)))
        #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.B()", weight: 1)])
    }

    @Test func aConstructionDoesNotFallBackToANamedConstructor() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [
                Member(name: "_internal", kind: .initializer, accessLevel: .private, isNamedConstructor: true)
            ],
            site: CallSite(receiver: .type("B"), methodName: "B", isConstruction: true)))
        #expect(graph.edges.isEmpty)
    }

    @Test func aConstructionFallsBackToTheUnnamedConstructorBesideANamedOne() {
        let graph = CallGraphBuilder().build(from: artifact(
            constructedMembers: [
                Member(name: "init", kind: .initializer, accessLevel: .internal),
                Member(name: "named", kind: .initializer, accessLevel: .internal, isNamedConstructor: true)
            ],
            site: CallSite(receiver: .type("B"), methodName: "B", isConstruction: true)))
        #expect(graph.edges == [CallGraph.Edge(from: "A.run()", to: "B.init()", weight: 1)])
    }
}
