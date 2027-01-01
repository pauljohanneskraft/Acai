import Testing
@testable import AcaiCore

/// See `EnrichmentTests` for the original `.unresolvedTypeName`/`.propertyChain`/`.ownProperty` coverage.
@Suite("Core: Deferred Call-Receiver Resolution")
struct DeferredCallReceiverResolutionTests {

    private func type(
        _ name: String,
        kind: TypeKind = .struct,
        accessLevel: AccessLevel = .internal,
        members: [Member] = [],
        nested: [TypeDeclaration] = [],
        file: String = "M/Sources/M/Caller.swift"
    ) -> TypeDeclaration {
        TypeDeclaration(
            id: name, name: name, qualifiedName: name,
            kind: kind, accessLevel: accessLevel,
            members: members, nestedTypes: nested,
            location: SourceLocation(filePath: file, line: 1, column: 1)
        )
    }

    private func method(_ name: String, callSites: [CallSite] = []) -> Member {
        Member(name: name, kind: .method, accessLevel: .internal, callSites: callSites)
    }

    private func artifact(_ types: [TypeDeclaration]) -> CodeArtifact {
        CodeArtifact(metadata: .init(sourceLanguage: .swift), types: types)
    }

    /// `.unresolvedTypeName` accepts a dotted qualified-path (`Outer.Inner.method()`), not just a
    /// simple name. An exact `qualifiedName` match resolves even when the simple name alone is
    /// ambiguous project-wide, and the promoted `.type` carries the resolved declaration's own simple
    /// name, never the dotted path.
    @Test func unresolvedTypeNameResolvesQualifiedPathDespiteAmbiguousSimpleName() {
        let innerA = TypeDeclaration(
            id: "OuterA.Payload", name: "Payload", qualifiedName: "OuterA.Payload", kind: .struct,
            accessLevel: .internal, members: [method("assist")],
            location: SourceLocation(filePath: "M/Sources/M/A.swift", line: 1, column: 1))
        let outerA = TypeDeclaration(
            id: "OuterA", name: "OuterA", qualifiedName: "OuterA", kind: .struct,
            accessLevel: .internal, nestedTypes: [innerA],
            location: SourceLocation(filePath: "M/Sources/M/A.swift", line: 1, column: 1))
        let innerB = TypeDeclaration(
            id: "OuterB.Payload", name: "Payload", qualifiedName: "OuterB.Payload", kind: .struct,
            accessLevel: .internal,
            location: SourceLocation(filePath: "M/Sources/M/B.swift", line: 1, column: 1))
        let outerB = TypeDeclaration(
            id: "OuterB", name: "OuterB", qualifiedName: "OuterB", kind: .struct,
            accessLevel: .internal, nestedTypes: [innerB],
            location: SourceLocation(filePath: "M/Sources/M/B.swift", line: 1, column: 1))
        let caller = type("Caller", members: [
            method("run", callSites: [
                CallSite(receiver: .unresolvedTypeName("OuterA.Payload"), methodName: "assist")
            ])
        ])
        let resolved = artifact([caller, outerA, outerB]).resolvingCallSiteReceivers()
        let site = resolved.types.first { $0.name == "Caller" }?.members.first?.callSites.first
        #expect(site?.receiver == .type("Payload"))
    }

    private let itemArray = TypeReference(name: "Array", genericArguments: [TypeReference(name: "Item")], isArray: true)

    private func member(_ name: String, _ kind: MemberKind, returning type: TypeReference?) -> Member {
        Member(name: name, kind: kind, accessLevel: .internal, type: type)
    }

    /// What a call on `chain` made inside `Owner`, which declares `members`, resolves to.
    private func receiver(of chain: MemberChain, ownerMembers members: [Member], _ others: [TypeDeclaration] = [])
        -> CallReceiver? {
        let site = CallSite(receiver: .memberChain(chain), methodName: "describe")
        let owner = type("Owner", members: members + [method("run", callSites: [site])])
        let item = type("Item", members: [method("describe")])
        let resolved = artifact([owner, item] + others).resolvingCallSiteReceivers()
        return resolved.types.first { $0.name == "Owner" }?.members.last?.callSites.first?.receiver
    }

    @Test func memberChainResolvesArrayPropertyElementType() {
        let chain = MemberChain(steps: [.property("items"), .element])
        #expect(receiver(of: chain, ownerMembers: [member("items", .property, returning: itemArray)]) == .type("Item"))
    }

    @Test func memberChainStaysUnresolvedForTheElementOfANonArray() {
        let chain = MemberChain(steps: [.property("box"), .element])
        let box = TypeReference(name: "Box", genericArguments: [TypeReference(name: "Item")])
        #expect(receiver(of: chain, ownerMembers: [member("box", .property, returning: box)]) == .memberChain(chain))
    }

    @Test func optionalArrayHasAnElementOnlyOnceUnwrapped() {
        var optional = itemArray
        optional.isOptional = true
        let items = member("items", .property, returning: optional)
        let wrapped = MemberChain(steps: [.property("items"), .element])
        let unwrapped = MemberChain(steps: [.property("items"), .unwrapped, .element])
        #expect(receiver(of: wrapped, ownerMembers: [items]) == .memberChain(wrapped))
        #expect(receiver(of: unwrapped, ownerMembers: [items]) == .type("Item"))
    }

    @Test(arguments: [(0, "Item"), (1, nil), (2, nil)])
    func tupleElementCarriesItsOwnType(position: Int, expected: String?) {
        let pair = TypeReference(
            name: "(Item, External)", genericArguments: [TypeReference(name: "Item"), TypeReference(name: "External")])
        let chain = MemberChain(steps: [.property("pair"), .tupleElement(position)])
        #expect(receiver(of: chain, ownerMembers: [member("pair", .property, returning: pair)])
            == expected.map(CallReceiver.type) ?? .memberChain(chain))
    }

    @Test func overloadsThatDisagreeResolveToNothing() {
        let chain = MemberChain(steps: [.call("load"), .element])
        let agreeing = [member("load", .method, returning: itemArray), member("load", .method, returning: itemArray)]
        #expect(receiver(of: chain, ownerMembers: agreeing) == .type("Item"))
        let disagreeing = agreeing + [member("load", .method, returning: TypeReference(name: "Item"))]
        #expect(receiver(of: chain, ownerMembers: disagreeing) == .memberChain(chain))
    }

    @Test func overloadsMayDifferInOptionality() {
        var optionalItem = TypeReference(name: "Item")
        optionalItem.isOptional = true
        let finds = [member("find", .method, returning: TypeReference(name: "Item")),
                     member("find", .method, returning: optionalItem)]
        #expect(receiver(of: MemberChain(steps: [.call("find")]), ownerMembers: finds) == .type("Item"))

        var optionalArray = itemArray
        optionalArray.isOptional = true
        let loads = [member("load", .method, returning: itemArray), member("load", .method, returning: optionalArray)]
        let element = MemberChain(steps: [.call("load"), .element])
        #expect(receiver(of: element, ownerMembers: loads) == .memberChain(element))
    }

    @Test func ambiguousTypeNameResolvesToNothing() {
        let chain = MemberChain(steps: [.property("items"), .element])
        let namesake = TypeDeclaration(
            id: "Other.Item", name: "Item", qualifiedName: "Item", kind: .struct, accessLevel: .internal)
        #expect(receiver(
            of: chain, ownerMembers: [member("items", .property, returning: itemArray)], [namesake])
            == .memberChain(chain))
    }

    /// `Base` and `Derived` inherit from each other, as an unfinished edit can leave them.
    @Test func memberIsFoundOnASupertype() {
        var derived = type("Derived")
        derived.inheritedTypes = [TypeReference(name: "Base")]
        var base = type("Base", kind: .protocol, members: [member("load", .method, returning: itemArray)])
        base.inheritedTypes = [TypeReference(name: "Derived")]
        let found = MemberChain(rootTypeName: "Derived", steps: [.call("load"), .element])
        let missing = MemberChain(rootTypeName: "Derived", steps: [.call("missing"), .element])
        #expect(receiver(of: found, ownerMembers: [], [derived, base]) == .type("Item"))
        #expect(receiver(of: missing, ownerMembers: [], [derived, base]) == .memberChain(missing))
    }

    /// `.ownMethodReturn` promotes to a same-type method's declared return type — the cross-file
    /// same-type method-return-local case (`let x = compute(); x.method()`).
    @Test func ownMethodReturnResolvesMethodReturnType() {
        let widget = type("Widget", members: [method("use")])
        let worker = type("Worker", members: [
            method("compute", callSites: []),
            method("run", callSites: [
                CallSite(receiver: .ownMethodReturn(methodName: "compute", remainingHops: []), methodName: "use")
            ])
        ])
        var computingWorker = worker
        computingWorker.members[0].type = TypeReference(name: "Widget")
        let resolved = artifact([computingWorker, widget]).resolvingCallSiteReceivers()
        let site = resolved.types.first { $0.name == "Worker" }?.members.first { $0.name == "run" }?.callSites.first
        #expect(site?.receiver == .type("Widget"))
    }

    @Test func ownMethodReturnStaysUnresolvedWhenMethodIsAbsent() {
        let worker = type("Worker", members: [
            method("run", callSites: [
                CallSite(receiver: .ownMethodReturn(methodName: "missing", remainingHops: []), methodName: "use")
            ])
        ])
        let resolved = artifact([worker]).resolvingCallSiteReceivers()
        let site = resolved.types.first { $0.name == "Worker" }?.members.first { $0.name == "run" }?.callSites.first
        #expect(site?.receiver == .ownMethodReturn(methodName: "missing", remainingHops: []))
    }

    @Test func receiversInNestedTypesAndFreeFunctionsAreResolved() {
        let caller = method("run", callSites: [
            CallSite(receiver: .unresolvedTypeName("Widget"), methodName: "use")
        ])
        let outer = type("Outer", nested: [type("Inner", members: [caller])])
        var unresolved = artifact([outer, type("Widget", members: [method("use")])])
        unresolved.freestandingFunctions = [caller]

        let resolved = unresolved.resolvingCallSiteReceivers()

        let nested = resolved.types.first { $0.name == "Outer" }?.nestedTypes.first?.members.first
        #expect(nested?.callSites.map(\.receiver) == [.type("Widget")])
        #expect(resolved.freestandingFunctions.first?.callSites.map(\.receiver) == [.type("Widget")])
    }
}
