import Foundation
import Testing
@testable import AcaiCore

@Suite("Core: Inferred edge origins")
struct InferredEdgeOriginTests {

    private func type(_ name: String, id: String? = nil, module: String, members: [Member] = []) -> TypeDeclaration {
        var type = TypeDeclaration(
            id: id ?? name, name: name, qualifiedName: id ?? name, kind: .struct, accessLevel: .public,
            members: members, location: SourceLocation(filePath: "Sources/\(module)/\(name).swift", line: 1, column: 1))
        type.module = module
        return type
    }

    private func member(
        _ name: String, _ kind: MemberKind, of type: String, file: String, line: Int = 1
    ) -> Member {
        Member(
            name: name, kind: kind, accessLevel: .internal, type: TypeReference(name: type),
            location: SourceLocation(filePath: file, line: line, column: 1))
    }

    private func artifact(_ types: [TypeDeclaration]) -> CodeArtifact {
        CodeArtifact(metadata: .init(sourceLanguage: .swift), types: types).enriched()
    }

    private let home = "Sources/Core/Host.swift"
    private let away = "Sources/Feature/Host+Feature.swift"

    @Test(arguments: [MemberKind.method, .property])
    func everyContributingMemberKeepsItsOrigin(memberKind: MemberKind) throws {
        let enriched = artifact([
            type("Target", module: "Shared"),
            type("Host", module: "Core", members: [
                member("first", memberKind, of: "Target", file: home, line: 3),
                member("second", memberKind, of: "Target", file: home, line: 5),
                member("third", memberKind, of: "Target", file: away, line: 7)
            ])
        ])

        try #require(enriched.relationships.count == 1)
        let edge = enriched.relationships[0]
        #expect(edge.origin == home)
        #expect(edge.originLine == 3)
        #expect(edge.furtherOrigins == [.init(filePath: home, line: 5), .init(filePath: away, line: 7)])
    }

    @Test func enrichingAgainAddsNoOrigins() {
        let once = artifact([
            type("Target", module: "Shared"),
            type("Host", module: "Core", members: [
                member("first", .method, of: "Target", file: home),
                member("second", .method, of: "Target", file: away)
            ])
        ])
        let twice = once.enriched()

        #expect(once.relationships.map(\.origins) == twice.relationships.map(\.origins))
        #expect(twice.relationships.map(\.origins.count) == [2])
    }

    @Test func anEdgeWithOneOriginEncodesNoFurtherOrigins() throws {
        let enriched = artifact([
            type("Target", module: "Shared"),
            type("Host", module: "Core", members: [member("only", .method, of: "Target", file: home)])
        ])
        let json = try #require(String(bytes: JSONEncoder().encode(enriched.relationships), encoding: .utf8))

        #expect(json.contains("originLine"))
        #expect(!json.contains("furtherOrigins"))
    }

    /// `Core` and `Feature` each declare from their own file that `Host` needs `Shared.Target`.
    @Test func couplingCountsEveryModuleThatDeclaresTheEdge() throws {
        let metrics = artifact([
            type("Target", module: "Shared"), type("Local", module: "Feature"),
            type("Host", module: "Core", members: [
                member("first", .method, of: "Target", file: home),
                member("second", .method, of: "Target", file: away)
            ])
        ]).computeMetrics()

        #expect(metrics.modules.map(\.name) == ["Core", "Feature", "Shared"])
        #expect(metrics.modules.map(\.efferentCoupling) == [1, 1, 0])
    }

    @Test func aCoveringEdgeKeepsTheOriginsOfTheWeakerOnes() {
        let enriched = artifact([
            type("Target", module: "Shared"), type("Local", module: "Feature"),
            type("Host", module: "Core", members: [
                member("held", .property, of: "Target", file: home, line: 3),
                member("used", .method, of: "Target", file: away, line: 7)
            ])
        ])

        #expect(enriched.relationships.map(\.kind) == [.composition])
        #expect(enriched.relationships.map(\.origins)
            == [[.init(filePath: home, line: 3), .init(filePath: away, line: 7)]])
        #expect(enriched.enriched().relationships.map(\.origins) == enriched.relationships.map(\.origins))
        #expect(enriched.computeMetrics().modules.map(\.efferentCoupling) == [1, 1, 0])
    }

    @Test func aCoveringEdgeWithoutAnOriginStillCountsForItsTypesOwnModule() {
        let enriched = CodeArtifact(
            metadata: .init(sourceLanguage: .swift),
            types: [
                type("Base", module: "Shared"), type("Local", module: "Feature"),
                type("Host", module: "Core", members: [member("used", .method, of: "Base", file: away, line: 7)])
            ],
            relationships: [Relationship(kind: .inheritance, source: "Host", target: "Base")]
        ).enriched()

        #expect(enriched.relationships.map(\.kind) == [.inheritance])
        #expect(enriched.relationships.map(\.origins) == [[.init(filePath: away, line: 7)]])
        #expect(enriched.computeMetrics().modules.map(\.efferentCoupling) == [1, 1, 0])
    }

    @Test func theStrongestEdgeOfAPairTakesTheOrigins() {
        func edge(_ kind: Relationship.Kind, line: Int) -> Relationship {
            Relationship(kind: kind, source: "Host", target: "Target", origin: home, originLine: line)
        }
        let reduced = RelationshipDeduplicator().reduced([
            edge(.dependency, line: 1), edge(.association, line: 2), edge(.composition, line: 3),
            edge(.conformance, line: 4), edge(.inheritance, line: 5)
        ])

        #expect(reduced.map(\.kind) == [.association, .conformance, .inheritance])
        #expect(reduced.map { $0.origins.map(\.line) } == [[2], [4, 1, 3], [5]])
    }

    private func colliding(member: Member) -> CodeArtifact {
        artifact([
            type("Widget", id: "Core.Widget", module: "Core"),
            type("Widget", id: "Feature.Widget", module: "Feature"),
            type("Host", module: "Core", members: [member])
        ])
    }

    @Test(arguments: [MemberKind.method, .property])
    func aMemberResolvesInTheModuleOfItsOwnFile(kind: MemberKind) {
        #expect(colliding(member: member("use", kind, of: "Widget", file: away)).relationships.map(\.target)
            == ["Feature.Widget"])
        #expect(colliding(member: member("use", kind, of: "Widget", file: home)).relationships.map(\.target)
            == ["Core.Widget"])
    }

    /// Without the fallback the name stays ambiguous here and becomes a self-edge once `Host`'s module resolves it.
    @Test func aMemberNamingItsOwnTypeFromAThirdModuleAddsNoEdge() {
        let elsewhere = member("use", .method, of: "Host", file: "Sources/Other/Host+Other.swift")
        let enriched = artifact([
            type("Host", id: "Core.Host", module: "Core", members: [elsewhere]),
            type("Host", id: "Feature.Host", module: "Feature")
        ])

        #expect(enriched.relationships.isEmpty)
    }

    /// `Other.Widget`, which a bare `Widget` can't name.
    private var nestedWidget: TypeDeclaration {
        var other = type("Other", id: "Feature.Other", module: "Feature")
        other.nestedTypes = [type("Widget", id: "Feature.Other.Widget", module: "Feature")]
        return other
    }

    @Test func aBareNameSkipsANestedTypeInTheMembersModule() {
        let enriched = artifact([
            type("Widget", id: "Core.Widget", module: "Core"), nestedWidget,
            type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: away)])
        ])

        #expect(enriched.relationships.map(\.target) == ["Core.Widget"])
    }

    @Test func aPrivateTypeIsNamedOnlyInItsOwnFile() {
        func target(privateIn file: String) -> [String] {
            var hidden = type("Widget", id: "\(file):Widget", module: "Feature")
            hidden.accessLevel = .private
            hidden.location = SourceLocation(filePath: file, line: 1, column: 1)
            return artifact([
                type("Widget", id: "Core.Widget", module: "Core"), hidden,
                type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: away)])
            ]).relationships.map(\.target)
        }

        #expect(target(privateIn: "Sources/Feature/Widget.swift") == ["Core.Widget"])
        #expect(target(privateIn: away) == ["\(away):Widget"])
    }

    @Test(arguments: [true, false])
    func aTypeTheMemberCannotNameDoesNotHideTheOneItNames(isNested: Bool) {
        var unreachable = type("Widget", id: "Sources/Feature/Private.swift:Widget", module: "Feature")
        unreachable.accessLevel = .private
        unreachable.location = SourceLocation(filePath: "Sources/Feature/Private.swift", line: 1, column: 1)
        if isNested { unreachable = nestedWidget }
        let enriched = artifact([
            type("Widget", id: "Core.Widget", module: "Core"),
            type("Widget", id: "Feature.Widget", module: "Feature"), unreachable,
            type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: away)])
        ])

        #expect(enriched.relationships.map(\.target) == ["Feature.Widget"])
    }

    /// Branches of an `#if` share one id; the same name in two files gets an id per file.
    @Test(arguments: [
        (["Feature.Widget", "Feature.Widget"], "Feature.Widget"),
        (["Sources/Feature/A.swift:Widget", "Sources/Feature/B.swift:Widget"], "Widget")
    ])
    func onlyOneIDInTheMembersModuleIsBoundTo(ids: [String], target: String) {
        let declared = ids.map { id in
            var widget = type("Widget", id: id, module: "Feature")
            if id.contains(":") {
                widget.location = SourceLocation(filePath: String(id.dropLast(":Widget".count)), line: 1, column: 1)
            }
            return widget
        }
        let enriched = artifact(declared + [
            type("Widget", id: "Core.Widget", module: "Core"),
            type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: away)])
        ])

        #expect(enriched.relationships.map(\.target) == [target])
    }

    @Test func aNameMeansTheSameInEveryFileOfTheOwnersModule() {
        func target(in file: String) -> [String] {
            var other = type("Other", id: "Core.Other", module: "Core")
            other.nestedTypes = [type("Widget", id: "Core.Other.Widget", module: "Core")]
            return artifact([
                type("Widget", id: "Core.Widget", module: "Core"), other,
                type("Widget", id: "Feature.Widget", module: "Feature"),
                type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: file)])
            ]).relationships.map(\.target)
        }

        #expect(target(in: home) == ["Core.Widget"])
        #expect(target(in: "Sources/Core/Host+More.swift") == ["Core.Widget"])
    }

    @Test(.timeLimit(.minutes(1)))
    func aSupertypeCycleEndsTheLookup() {
        var host = type("Host", module: "Core", members: [member("use", .method, of: "Widget", file: away)])
        host.inheritedTypes = [TypeReference(name: "Base")]
        var base = type("Base", module: "Core")
        base.inheritedTypes = [TypeReference(name: "Host")]

        #expect(artifact([host, base, type("Widget", id: "Feature.Widget", module: "Feature")])
            .relationships.map(\.target) == ["Feature.Widget"])
    }
}
