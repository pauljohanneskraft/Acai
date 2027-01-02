import SwiftSyntax
import AcaiCore

/// Bridges the type/member state `DeclarationVisitor` owns (`typeStack`, `protocolProperties`,
/// `globalVariables`) to the context `CallSiteTracker` (`scope`) needs but doesn't hold itself.
extension DeclarationVisitor {

    // MARK: - Stack Management

    var currentNamespace: String? {
        typeStack.last?.qualifiedName
    }

    func pushType(_ type: TypeDeclaration, memberBlock: MemberBlockSyntax) {
        typeStack.append(type)
        scope.pushTypeScope(
            memberBlock: memberBlock, inheritedPropertyNames: Set(extendedProtocolRequirements(of: type).keys))
    }

    func popType() {
        guard let completed = typeStack.popLast() else { return }
        scope.popTypeScope()
        if typeStack.isEmpty {
            declarations.types.append(completed)
        } else {
            typeStack[typeStack.count - 1].nestedTypes.append(completed)
        }
    }

    /// When the current type is a protocol extension, also seeds the extended protocol's own
    /// requirement properties — the extension's own member list never carries them, so a default
    /// implementation calling through one (`history.undo()`) would otherwise be unresolvable.
    func buildPropertyMap() -> [String: String] {
        guard let currentType = typeStack.last else { return [:] }
        var map = MemberIndex(members: currentType.members).propertyTypes
        map.merge(extendedProtocolRequirements(of: currentType)) { existing, _ in existing }
        return map
    }

    private func extendedProtocolRequirements(of type: TypeDeclaration) -> [String: String] {
        guard type.kind == .extension, let extendedProtocol = type.extensionOf else { return [:] }
        return protocolProperties[extendedProtocol] ?? [:]
    }

    func buildArrayElementPropertyMap() -> [String: ArrayElementType] {
        guard let currentType = typeStack.last else { return [:] }
        var map: [String: ArrayElementType] = [:]
        for member in currentType.members where member.kind == .property {
            if let type = member.type, type.isArray, let elementName = type.genericArguments.first?.name {
                map[member.name] = ArrayElementType(name: elementName, isOptional: type.isOptional)
            }
        }
        return map
    }

    func topLevelGlobalPropertyMap() -> [String: String] {
        Dictionary(
            declarations.globalVariables.compactMap { global in global.type.map { (global.name, $0.name) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Attaches every binding's initializer type references (e.g. `= Foo()`) to `members` — the
    /// signature misses these, so this surfaces construction dependencies for the coupling metrics.
    /// Skips accessor bodies (computed getters): a deeply nested `var body: some View { … }` could
    /// recurse far enough to overflow the stack.
    func attachingInitializerReferencedTypes(to members: [Member], from node: VariableDeclSyntax) -> [Member] {
        var referencedSet = Set<String>()
        for binding in node.bindings {
            if let value = binding.initializer?.value {
                referencedSet.formUnion(scope.callSites.referencedTypes(in: value))
            }
        }
        guard !referencedSet.isEmpty else { return members }
        let referenced = referencedSet.sorted()
        return members.map { member in
            var copy = member
            copy.referencedTypeNames = referenced
            return copy
        }
    }

    /// Call sites from `node`'s computed-accessor bodies and stored-property initializer expression,
    /// plus the accessors' writes and field reads; empty outside a type body — a top-level global's initializer
    /// is walked separately by the visitor's own top-level `FunctionCallExprSyntax` handling.
    func analysingPropertyBodies(of node: VariableDeclSyntax) -> PropertyBodyAnalysis {
        guard let currentType = typeStack.last else { return PropertyBodyAnalysis() }
        let context = CallSiteAccumulator(
            propertyMap: buildPropertyMap(), arrayElementPropertyMap: buildArrayElementPropertyMap(),
            enclosingTypeName: currentType.name)
        var analysis = scope.accessorAnalysis(
            from: node, in: context, isExtension: currentType.kind == .extension)
        analysis.callSites += scope.initializerCallSites(from: node, in: context)
        return analysis
    }

    /// The field-read scope of a function or initializer declared in the innermost type.
    func fieldReadScope(of node: some SyntaxProtocol) -> FieldReadScope {
        scope.fieldReadScope(declaredIn: node, isExtension: typeStack.last?.kind == .extension)
    }
}
