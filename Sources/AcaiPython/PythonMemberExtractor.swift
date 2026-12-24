import AcaiCore
import AcaiTreeSitter

// MARK: - PythonMemberExtractor

/// Shapes a `Member` value from an already-parsed method/field node plus its already-resolved pieces
/// (parameters, return type, call sites, assignments, field reads) — mirrors `AcaiSwift`'s
/// `MemberExtractor`: this never resolves a call site or reads `PythonExtractor`'s declaration state
/// itself, it only builds the value from what the caller already computed.
struct PythonMemberExtractor {
    let context: SourceFileContext
    let typeReferences: PythonTypeReferenceResolver

    /// Short-circuit `and`/`or` are excluded so the metric stays consistent across languages
    /// (several grammars model them as generic binary nodes rather than decision points).
    static let branchNodeKinds: Set<String> = [
        "if_statement", "elif_clause", "for_statement", "while_statement", "except_clause",
        "case_clause"
    ]

    struct Signature {
        let decorators: [String]
        let parameters: [Parameter]
        let returnType: TypeReference?
        let accessLevel: AccessLevel
    }

    struct ResolvedReferences {
        let callSites: [CallSite]
        let assignments: [VariableAssignment]
        let fieldReads: [FieldAccess]
    }

    func callable(_ node: Node, signature: Signature, references: ResolvedReferences) -> Member {
        let name = node.child(byFieldName: "name").map { $0.text(in: context) } ?? "_anonymous"
        let decoratorTails = Set(signature.decorators.map { $0.components(separatedBy: ".").last ?? $0 })
        let isProperty = declaresProperty(decorators: signature.decorators)
        var params = signature.parameters
        if let first = params.first, isProperty || first.internalName == "self" || first.internalName == "cls" {
            params.removeFirst()
        }

        var kind: MemberKind = (name == "__init__") ? .initializer : .method
        var modifiers: [Modifier] = []
        var isComputed = false

        if isProperty {
            kind = .property
            isComputed = true
        }
        if decoratorTails.contains("staticmethod") { modifiers.append(.static) }
        if decoratorTails.contains("classmethod") { modifiers.append(.class) }
        if decoratorTails.contains("abstractmethod") { modifiers.append(.abstract) }
        if decoratorTails.contains("final") { modifiers.append(.final) }
        // Catches `@override`, `@typing.override` and `@typing_extensions.override` alike, since
        // decoratorTails already strips the module qualifier down to the bare decorator name.
        if decoratorTails.contains("override") { modifiers.append(.override) }
        if node.hasDirectChildText("async", in: context) { modifiers.append(.async) }

        let body = node.child(byFieldName: "body")
        return Member(
            name: name,
            kind: kind,
            accessLevel: signature.accessLevel,
            modifiers: modifiers,
            // A constructor has no return type, so an annotated `def __init__(…) -> None` must not
            // record one — the diagram would otherwise print a return type no other language's
            // constructor carries.
            type: kind == .initializer ? nil : signature.returnType,
            parameters: params,
            isComputed: isComputed,
            annotations: signature.decorators,
            location: node.location(in: context),
            callSites: references.callSites,
            assignments: references.assignments,
            fieldReads: references.fieldReads,
            referencedTypeNames: body?.referencedTypeNames(in: context) ?? [],
            cyclomaticComplexity: body?.cyclomaticComplexity(branchKinds: Self.branchNodeKinds)
        )
    }

    /// A `cached_property` is no accessor: Python lets an instance assign over its cached value.
    func accessorRole(decorators: [String]) -> AccessorRole? {
        let tails = Set(decorators.map { $0.components(separatedBy: ".").last ?? $0 })
        if tails.contains("property") || tails.contains("getter") { return .getter }
        if tails.contains("setter") { return .setter }
        if tails.contains("deleter") { return .deleter }
        return nil
    }

    func declaresProperty(decorators: [String]) -> Bool {
        accessorRole(decorators: decorators) != nil
            || decorators.contains { ($0.components(separatedBy: ".").last ?? $0) == "cached_property" }
    }

    func field(
        name: String,
        type: TypeReference?,
        accessLevel: AccessLevel,
        location: SourceLocation,
        callSites: [CallSite] = [],
        initialValue: VariableAssignment.Value? = nil,
        referencedTypeNames: [String] = []
    ) -> Member {
        Member(
            name: name,
            kind: .property,
            accessLevel: accessLevel,
            type: type,
            location: location,
            callSites: callSites,
            initialValue: initialValue,
            referencedTypeNames: referencedTypeNames
        )
    }

    /// Built only from methods with an explicit `-> Type` (Python has no return-type inference to
    /// fall back to); ambiguous overloaded names are dropped rather than guessed.
    func methodReturnTypeMap(fromMethodNodes methodNodes: [(node: Node, decorators: [String])]) -> [String: String] {
        var returnTypes = UnambiguousTypeNames()
        for method in methodNodes {
            guard let nameNode = method.node.child(byFieldName: "name"),
                  let returnTypeNode = method.node.child(byFieldName: "return_type"),
                  let returnType = typeReferences.resolve(fromTypeField: returnTypeNode)
            else { continue }
            returnTypes.record(returnType.name, for: nameNode.text(in: context))
        }
        return returnTypes.resolved
    }

    func propertyMap(from fields: [Member]) -> [String: String] {
        var map: [String: String] = [:]
        for field in fields {
            if let typeName = field.type?.name { map[field.name] = typeName }
        }
        return map
    }

    /// `self.x = …` inside methods is the only place idiomatic Python declares instance attributes,
    /// so this synthesises properties from those assignments, skipping ones already in `existing`.
    func synthesizeSelfFields(
        fromMethods methods: [(node: Node, decorators: [String])],
        existing: Set<String>,
        declaredTypeNames: Set<String>,
        accessLevel: (String) -> AccessLevel
    ) -> [Member] {
        var seen = existing
        var fields: [Member] = []
        for method in methods {
            guard let body = method.node.child(byFieldName: "body") else { continue }
            for assign in assignmentNodes(in: body) {
                guard let left = assign.child(byFieldName: "left"), left.nodeType == "attribute",
                      let object = left.child(byFieldName: "object"), object.nodeType == "identifier",
                      object.text(in: context) == "self",
                      let attr = left.child(byFieldName: "attribute") else { continue }
                let name = attr.text(in: context)
                guard !seen.contains(name) else { continue }
                seen.insert(name)
                let type = assign.child(byFieldName: "type").flatMap { typeReferences.resolve(fromTypeField: $0) }
                    ?? constructedType(
                        fromAssignmentRight: assign.child(byFieldName: "right"), declaredTypeNames: declaredTypeNames
                    )
                fields.append(field(
                    name: name, type: type, accessLevel: accessLevel(name), location: assign.location(in: context)
                ))
            }
        }
        return fields
    }

    /// Mirrors the construction check call-site resolution already applies to locals: a direct
    /// `Foo()` construction of a same-file declared type (not `foo.Bar()`), when there's no type
    /// annotation.
    private func constructedType(fromAssignmentRight right: Node?, declaredTypeNames: Set<String>) -> TypeReference? {
        guard let call = right, call.nodeType == "call",
              let function = call.child(byFieldName: "function"), function.nodeType == "identifier",
              declaredTypeNames.contains(function.text(in: context))
        else { return nil }
        return TypeReference(name: function.text(in: context))
    }

    private func assignmentNodes(in body: Node) -> [Node] {
        var found: [Node] = []
        body.walkNamedPreorder { node in
            if node.nodeType == "assignment" || node.nodeType == "augmented_assignment" {
                found.append(node)
            }
        }
        return found
    }
}
