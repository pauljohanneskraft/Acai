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
    private var propertyNamesStack: [Set<String>] = []

    let callSites: CallSiteCollector
    let signatures = DeclarationSignatureExtractor()
    private let sourceLocations: SourceLocationResolver

    init(knownTypeNames: Set<String>, builtInTypeNames: Set<String>, sourceLocations: SourceLocationResolver) {
        self.callSites = CallSiteCollector(
            knownTypeNames: knownTypeNames, builtInTypeNames: builtInTypeNames, sourceLocations: sourceLocations)
        self.sourceLocations = sourceLocations
    }

    /// Tracks one property body of `enclosing`'s innermost type.
    private init(body context: CallSiteAccumulator, of enclosing: CallSiteTracker) {
        callSites = enclosing.callSites
        sourceLocations = enclosing.sourceLocations
        methodReturnsStack = [enclosing.currentMethodReturns]
        methodNameMapStack = [enclosing.currentMethodNames]
        propertyNamesStack = [enclosing.currentPropertyNames]
        callSiteState = context
    }

    var currentMethodReturns: OwnMethodReturns { methodReturnsStack.last ?? OwnMethodReturns() }
    var currentMethodNames: Set<String> { methodNameMapStack.last ?? [] }
    private var currentPropertyNames: Set<String> { propertyNamesStack.last ?? [] }

    // MARK: - Type scope, driven by `DeclarationVisitor.pushType`/`popType`

    func pushTypeScope(memberBlock: MemberBlockSyntax, inheritedPropertyNames: Set<String>) {
        methodReturnsStack.append(OwnMethodReturns(memberBlock: memberBlock, collector: callSites))
        methodNameMapStack.append(methodNames(from: memberBlock))
        propertyNamesStack.append(propertyNames(in: memberBlock.members).union(inheritedPropertyNames))
    }

    func popTypeScope() {
        methodReturnsStack.removeLast()
        methodNameMapStack.removeLast()
        propertyNamesStack.removeLast()
    }

    private func methodNames(from memberBlock: MemberBlockSyntax) -> Set<String> {
        Set(memberBlock.members.compactMap { $0.decl.as(FunctionDeclSyntax.self)?.name.text })
    }

    private func propertyNames(in members: MemberBlockItemListSyntax) -> Set<String> {
        members.reduce(into: []) { names, member in
            if let property = member.decl.as(VariableDeclSyntax.self) {
                for binding in property.bindings { names.formUnion(DeclaredNames(in: binding.pattern).names) }
            } else if let active = member.decl.as(IfConfigDeclSyntax.self)?.clauses.first,
                      case .decls(let nested) = active.elements {
                names.formUnion(propertyNames(in: nested))
            }
        }
    }

    // MARK: - Function-body state

    func resetCallSiteState(
        propertyMap: [String: String], arrayElementPropertyMap: [String: ArrayElementType],
        parameterClause: FunctionParameterClauseSyntax, fieldReadScope: FieldReadScope,
        enclosingTypeName: String?
    ) {
        callSiteState = CallSiteAccumulator(
            fieldReadScope: fieldReadScope,
            propertyMap: propertyMap,
            arrayElementPropertyMap: arrayElementPropertyMap,
            bindings: LocalBindings(parameterBindings(from: parameterClause)),
            enclosingTypeName: enclosingTypeName
        )
    }

    /// The field-read scope of a member declared in the innermost type, over the names `node` declares.
    func fieldReadScope(declaredIn node: some SyntaxProtocol, isExtension: Bool) -> FieldReadScope {
        FieldReadScope(
            propertyNames: currentPropertyNames, declaredNames: DeclaredNames(in: node).names,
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

    func enterNestedFunction(_ function: FunctionDeclSyntax) {
        enterScope()
        bindUnproven(Set(function.genericParameterClause?.parameters.map(\.name.text) ?? []))
        callSiteState.bindings.bind(parameterBindings(from: function.signature.parameterClause))
    }

    /// The parameter's element type is resolved against the scope around the closure.
    func enterClosure(_ closure: ClosureExprSyntax) {
        let iterationParameter = callSites.iterationParameterBinding(of: closure, in: bindingScope())
        callSiteState.bindings.enterScope()
        callSiteState.bindings.bind(callSites.parameterNames(of: closure), to: .unproven)
        if let iterationParameter {
            callSiteState.bindings.bind(iterationParameter.name, to: iterationParameter.origin)
        }
    }

    /// A name isn't in scope inside its own initializer.
    func endLocalBindings(_ bindings: PatternBindingListSyntax) {
        for binding in bindings {
            callSiteState.bindings.bind(callSites.localBindings(from: binding, in: bindingScope()))
        }
    }

    func beginConditionBinding(_ node: OptionalBindingConditionSyntax) {
        record(callSites.fieldRead(from: node, in: callSiteState.fieldReadScope))
    }

    func endConditionBinding(_ node: OptionalBindingConditionSyntax) {
        callSiteState.bindings.bind(callSites.localBindings(from: node, in: bindingScope()))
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

    /// Call sites, writes and field reads gathered from every accessor body of a type-level `var`/`let`
    /// declaration, so a method reached only from a computed property (a SwiftUI `body`, a derived
    /// value) is not mistaken for dead code, and the property joins its fields' cohesion cluster.
    func accessorAnalysis(
        from node: VariableDeclSyntax, in context: CallSiteAccumulator, isExtension: Bool
    ) -> PropertyBodyAnalysis {
        var analysis = PropertyBodyAnalysis()
        for binding in node.bindings {
            guard let accessor = binding.accessorBlock else { continue }
            var context = context
            context.fieldReadScope = fieldReadScope(declaredIn: accessor, isExtension: isExtension)
            let body = bodyAnalysis(of: accessor, in: context)
            analysis.callSites.append(contentsOf: body.callSites)
            analysis.assignments.append(contentsOf: body.assignments)
            analysis.fieldReads.append(contentsOf: body.fieldReads)
            analysis.deferredFieldReads.append(contentsOf: body.deferredFieldReads)
        }
        return analysis
    }

    /// The initializer-expression analogue of `accessorCallSites` (`static let light = make(isDark:
    /// false)`), which only walks computed accessor bodies. Without this, a call made only from a
    /// stored property's initializer is invisible to the call graph.
    func initializerCallSites(from node: VariableDeclSyntax, in context: CallSiteAccumulator) -> [CallSite] {
        node.bindings.compactMap { $0.initializer?.value }.flatMap { bodyAnalysis(of: $0, in: context).callSites }
    }

    private func bodyAnalysis(of body: some SyntaxProtocol, in context: CallSiteAccumulator) -> PropertyBodyAnalysis {
        let walker = AccessorCallSiteWalker(scope: CallSiteTracker(body: context, of: self))
        walker.walk(body)
        return walker.analysis
    }

    // MARK: - Call-Site, Assignment & Field-Read Recording

    func recordCallSite(
        from node: FunctionCallExprSyntax, scope: CallSiteScope,
        topLevelGlobalPropertyMap: @autoclosure () -> [String: String]
    ) {
        switch scope {
        case .functionBody:
            // Bindings stay out of field-read detection, so they're laid over the properties only here.
            if let site = callSites.callSite(
                from: node, propertyMap: callSiteState.receiverMap, enclosingTypeName: callSiteState.enclosingTypeName,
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
        topLevelGlobalPropertyMap: @autoclosure () -> [String: String]
    ) {
        switch scope {
        case .functionBody:
            if let site = callSites.subscriptCallSite(
                from: node, propertyMap: callSiteState.receiverMap, enclosingTypeName: callSiteState.enclosingTypeName,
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
        if callSiteState.bindings[node.baseName.text] == nil, callSites.isBareReferenceUse(node),
           let site = callSites.methodReference(
            from: node, propertyMap: callSiteState.propertyMap, methodNames: currentMethodNames) {
            callSiteState.pendingCallSites.append(site)
        }
    }
}
