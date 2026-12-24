import SwiftSyntax
import AcaiCore

/// Where a `FunctionCallExprSyntax` was found: inside a function/closure body, at bare top-level
/// script scope, or neither (e.g. a default parameter value) — a call `recordCallSite` attaches
/// nowhere.
enum CallSiteScope {
    case functionBody
    case fileScope
    case other
}

/// Owns everything `DeclarationVisitor` needs to collect call sites, assignments and field reads
/// while it walks a file. Expression-shape interpretation stays in `CallSiteCollector` (held here,
/// stateless); this is the traversal-state counterpart the visitor drives through push/pop and
/// begin/end calls, supplying the type/member context it doesn't own itself.
final class CallSiteTracker {
    private(set) var callSiteState = CallSiteAccumulator()
    private(set) var topLevelCallSites: [CallSite] = []
    private(set) var topLevelGlobalReceiverOriginMap: [String: CallReceiver] = [:]

    private var methodReturnsStack: [OwnMethodReturns] = []
    private var methodNameMapStack: [Set<String>] = []

    let callSites: CallSiteCollector
    let signatures = DeclarationSignatureExtractor()
    private let sourceLocations: SourceLocationResolver

    init(knownTypeNames: Set<String>, builtInTypeNames: Set<String>, sourceLocations: SourceLocationResolver) {
        self.callSites = CallSiteCollector(
            knownTypeNames: knownTypeNames, builtInTypeNames: builtInTypeNames, sourceLocations: sourceLocations)
        self.sourceLocations = sourceLocations
    }

    var currentMethodReturns: OwnMethodReturns { methodReturnsStack.last ?? OwnMethodReturns() }
    var currentMethodNames: Set<String> { methodNameMapStack.last ?? [] }

    // MARK: - Type scope, driven by `DeclarationVisitor.pushType`/`popType`

    func pushTypeScope(memberBlock: MemberBlockSyntax) {
        methodReturnsStack.append(OwnMethodReturns(memberBlock: memberBlock, collector: callSites))
        methodNameMapStack.append(methodNames(from: memberBlock))
    }

    func popTypeScope() {
        methodReturnsStack.removeLast()
        methodNameMapStack.removeLast()
    }

    private func methodNames(from memberBlock: MemberBlockSyntax) -> Set<String> {
        Set(memberBlock.members.compactMap { $0.decl.as(FunctionDeclSyntax.self)?.name.text })
    }

    // MARK: - Function-body state

    func resetCallSiteState(
        propertyMap: [String: String], arrayElementPropertyMap: [String: ArrayElementType],
        parameterClause: FunctionParameterClauseSyntax, fieldReadScope: FieldReadScope
    ) {
        callSiteState = CallSiteAccumulator(
            fieldReadScope: fieldReadScope,
            propertyMap: propertyMap,
            arrayElementPropertyMap: arrayElementPropertyMap,
            bindings: LocalBindings(parameterBindings(from: parameterClause))
        )
    }

    /// The field-read scope of a member declared in the innermost type, over the names `node` declares.
    func fieldReadScope(
        propertyMap: [String: String], declaredIn node: some SyntaxProtocol, isExtension: Bool
    ) -> FieldReadScope {
        FieldReadScope(
            propertyMap: propertyMap, declaredNames: DeclaredNames(in: node).names,
            methodNames: currentMethodNames, defersUnknownNames: isExtension)
    }

    func clearCallSiteState() {
        callSiteState = CallSiteAccumulator()
    }

    // MARK: - Lexical Scopes

    func enterScope() {
        callSiteState.bindings.enterScope()
    }

    func exitScope() {
        callSiteState.bindings.exitScope()
    }

    func resetToEnclosingScope() {
        callSiteState.bindings.resetToEnclosingScope()
    }

    func bindUnproven(_ names: Set<String>) {
        callSiteState.bindings.bind(names, to: .unproven)
    }

    func enterNestedFunction(parameterClause: FunctionParameterClauseSyntax) {
        callSiteState.bindings.enterScope()
        for (name, origin) in parameterBindings(from: parameterClause) {
            callSiteState.bindings.bind(name, to: origin)
        }
    }

    /// The parameter's element type is resolved against the scope around the closure.
    func enterClosure(_ closure: ClosureExprSyntax, enclosingTypeName: String?) {
        let iterationParameter = callSites.iterationParameterBinding(
            of: closure, in: bindingScope(enclosingTypeName: enclosingTypeName))
        callSiteState.bindings.enterScope()
        callSiteState.bindings.bind(callSites.parameterNames(of: closure), to: .unproven)
        if let iterationParameter {
            callSiteState.bindings.bind(iterationParameter.name, to: iterationParameter.origin)
        }
    }

    /// A name isn't in scope inside its own initializer.
    func endLocalBindings(_ bindings: PatternBindingListSyntax) {
        for binding in bindings {
            let origin = callSites.localBinding(from: binding, in: bindingScope())
            callSiteState.bindings.bind(DeclaredNames(in: binding.pattern).names, to: .unproven)
            if let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
                callSiteState.bindings.bind(name, to: origin ?? .unproven)
            }
        }
    }

    func beginConditionBinding(_ node: OptionalBindingConditionSyntax) {
        record(callSites.fieldRead(from: node, in: callSiteState.fieldReadScope))
    }

    func endConditionBinding(_ node: OptionalBindingConditionSyntax) {
        let origin = callSites.localBinding(from: node, in: bindingScope())
        callSiteState.bindings.bind(DeclaredNames(in: node.pattern).names, to: .unproven)
        if let name = node.pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
            callSiteState.bindings.bind(name, to: origin ?? .unproven)
        }
    }

    // MARK: - Top-level (script-style) call collection

    func recordTopLevelGlobalReceiverOrigins(from bindings: PatternBindingListSyntax) {
        for binding in bindings {
            guard let local = callSites.localBinding(from: binding), case .deferred(let receiver) = local.origin
            else { continue }
            topLevelGlobalReceiverOriginMap[local.name] = receiver
        }
    }

    // MARK: - Property-accessor / initializer call sites

    /// Call sites and field reads gathered from every accessor body of a type-level `var`/`let`
    /// declaration, so a method reached only from a computed property (a SwiftUI `body`, a derived
    /// value) is not mistaken for dead code, and the property joins its fields' cohesion cluster.
    func accessorAnalysis(
        from node: VariableDeclSyntax, propertyMap: [String: String], enclosingTypeName: String?,
        isExtension: Bool
    ) -> PropertyBodyAnalysis {
        var analysis = PropertyBodyAnalysis()
        for binding in node.bindings {
            guard let accessor = binding.accessorBlock else { continue }
            let readScope = fieldReadScope(propertyMap: propertyMap, declaredIn: accessor, isExtension: isExtension)
            let walker = propertyCallSiteWalker(
                propertyMap: propertyMap, enclosingTypeName: enclosingTypeName, fieldReadScope: readScope)
            walker.walk(accessor)
            analysis.callSites.append(contentsOf: walker.collected)
            analysis.fieldReads.append(contentsOf: walker.fieldReads)
            analysis.deferredFieldReads.append(contentsOf: walker.deferredFieldReads)
        }
        return analysis
    }

    /// The initializer-expression analogue of `accessorCallSites` (`static let light = make(isDark:
    /// false)`), which only walks computed accessor bodies. Without this, a call made only from a
    /// stored property's initializer is invisible to the call graph.
    func initializerCallSites(
        from node: VariableDeclSyntax, propertyMap: [String: String], enclosingTypeName: String?
    ) -> [CallSite] {
        var sites: [CallSite] = []
        for binding in node.bindings {
            guard let value = binding.initializer?.value else { continue }
            let walker = propertyCallSiteWalker(
                propertyMap: propertyMap, enclosingTypeName: enclosingTypeName)
            walker.walk(value)
            sites.append(contentsOf: walker.collected)
        }
        return sites
    }

    private func propertyCallSiteWalker(
        propertyMap: [String: String], enclosingTypeName: String?, fieldReadScope: FieldReadScope? = nil
    ) -> AccessorCallSiteWalker {
        AccessorCallSiteWalker(
            collector: callSites, propertyMap: propertyMap, enclosingTypeName: enclosingTypeName,
            methodReturnTypes: currentMethodReturns.scalar, methodNames: currentMethodNames,
            fieldReadScope: fieldReadScope)
    }

    // MARK: - Call-Site, Assignment & Field-Read Recording

    func recordCallSite(
        from node: FunctionCallExprSyntax, scope: CallSiteScope,
        enclosingTypeName: String?, topLevelGlobalPropertyMap: @autoclosure () -> [String: String]
    ) {
        switch scope {
        case .functionBody:
            // Bindings stay out of field-read detection, so they're laid over the properties only here.
            if let site = callSites.callSite(
                from: node, propertyMap: callSiteState.receiverMap, enclosingTypeName: enclosingTypeName,
                knownLocalNames: callSiteState.bindings.names) ?? callSites.deferredCallSite(
                    from: node, localReceiverOriginMap: callSiteState.bindings.deferredOrigins) {
                callSiteState.pendingCallSites.append(site)
            }
        case .fileScope:
            if let site = callSites.callSite(
                from: node, propertyMap: topLevelGlobalPropertyMap(), enclosingTypeName: nil)
                ?? callSites.deferredCallSite(
                    from: node, localReceiverOriginMap: topLevelGlobalReceiverOriginMap) {
                // Its calls have nowhere to attach as a member, so they're recorded separately and
                // given a synthetic reachable member in `buildArtifact()`.
                topLevelCallSites.append(site)
            }
        case .other:
            break
        }
    }

    /// The `subscriptCallSite`-producing analogue of `recordCallSite`: no deferred/iteration-closure
    /// resolution, since `CallSiteCollector.subscriptCallSite` never defers — it either resolves now
    /// or is dropped.
    func recordSubscriptCallSite(
        from node: SubscriptCallExprSyntax, scope: CallSiteScope,
        enclosingTypeName: String?, topLevelGlobalPropertyMap: @autoclosure () -> [String: String]
    ) {
        switch scope {
        case .functionBody:
            if let site = callSites.subscriptCallSite(
                from: node, propertyMap: callSiteState.receiverMap, enclosingTypeName: enclosingTypeName,
                knownLocalNames: callSiteState.bindings.names) {
                callSiteState.pendingCallSites.append(site)
            }
        case .fileScope:
            if let site = callSites.subscriptCallSite(
                from: node, propertyMap: topLevelGlobalPropertyMap(), enclosingTypeName: nil) {
                topLevelCallSites.append(site)
            }
        case .other:
            break
        }
    }

    func recordAssignment(from node: SequenceExprSyntax) {
        guard let assignment = callSites.assignment(from: node) else { return }
        callSiteState.pendingAssignments.append(assignment)
    }

    private func record(_ read: FieldRead?) {
        switch read {
        case .resolved(let access):
            callSiteState.pendingFieldReads.append(access)
        case .deferred(let access):
            callSiteState.pendingDeferredFieldReads.append(access)
        case nil:
            break
        }
    }

    func recordFieldReadAndMethodReference(from node: DeclReferenceExprSyntax) {
        record(callSites.fieldRead(from: node, in: callSiteState.fieldReadScope))
        if callSites.isBareReferenceUse(node),
           let site = callSites.methodReference(
            from: node, propertyMap: callSiteState.propertyMap, methodNames: currentMethodNames) {
            callSiteState.pendingCallSites.append(site)
        }
    }
}
