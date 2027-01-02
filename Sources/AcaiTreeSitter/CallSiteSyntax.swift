import AcaiCore

// MARK: - CallSiteSyntax

/// One language's answer to "is this node a call, and what does it call?".
///
/// A conformer classifies a single node and holds no mutable state, so a plugin's own collaborator
/// types can hold one — the walk and scope merging live in ``CallSiteResolver`` and ``BodyWalker``.
public protocol CallSiteSyntax {

    var context: SourceFileContext { get }

    func resolveCallSite(_ node: Node, scope: CallSiteScope) -> CallSite?

    /// One entry per argument, holding its label if spelled. Default: the `arguments` field, unlabelled.
    func callArguments(of node: Node) -> [String?]?

    /// The node types ``resolveCallSite(_:scope:)`` can answer for; `nil` asks it about every named node.
    var callNodeTypes: Set<String>? { get }

    /// The node types ``localBinding(at:scope:)`` can answer for.
    var localBindingNodeTypes: Set<String> { get }

    /// The name and provably-declared type of the local this node declares, so calls on locals resolve
    /// (`var x = Foo(); x.method()`). A later binding for the same name wins. Default: no locals.
    func localBinding(at node: Node, scope: CallSiteScope) -> (name: String, type: String)?
}

extension CallSiteSyntax {

    public var localBindingNodeTypes: Set<String> { [] }

    public func localBinding(at node: Node, scope: CallSiteScope) -> (name: String, type: String)? { nil }

    public func callArguments(of node: Node) -> [String?]? {
        node.child(byFieldName: "arguments").map { Array(repeating: nil, count: $0.namedChildCount) }
    }
}

// MARK: - CallSiteResolver

/// Collects a body's call sites, in source (pre-order) order.
public struct CallSiteResolver {

    private let syntax: any CallSiteSyntax
    private let table: NodeRoleTable

    public init(syntax: any CallSiteSyntax) {
        self.syntax = syntax
        table = NodeRoleTable(NodeRoleTypes(
            calls: syntax.callNodeTypes, localBindings: syntax.localBindingNodeTypes))
    }

    /// Worth walking even when no properties are known, since `this`/`self` and `TypeName.method()`
    /// calls are still resolvable.
    public func callSites(in body: Node?, scope: CallSiteScope) -> [CallSite] {
        guard let body else { return [] }
        var collector = CallSiteCollector(syntax: syntax, scope: scope)
        body.collect(with: table) { collector.visit($0) }
        return collector.callSites()
    }
}

// MARK: - MemberReceiver

/// A call's receiver expression, decomposed into the three shapes the shared decision tree knows.
///
/// Grammars disagree on how they spell each one — a field-name grammar nests a member access under
/// `object`/`field` fields, Kotlin nests `navigation_expression`s, Dart flattens the whole call into
/// sibling selectors — so a language answers in these terms and the tree stays one implementation.
public enum MemberReceiver {

    /// `this` / `self`.
    case selfExpression

    /// A bare name: the `a` of `a.method()`.
    case name(String)

    /// `<object>.<hop>`: the receiver is itself a member access, as in the `a.b` of `a.b.method()`.
    case memberAccess(object: Node, hop: String)
}

/// One grammar's answer to "what shape is this receiver expression?".
public protocol MemberReceiverSyntax {

    func receiver(_ node: Node) -> MemberReceiver?
}

/// Receiver decomposition for grammars that expose a member access through `object` and a named
/// member field — Java's `field_access`, JS's `member_expression`, Python's `attribute`.
struct FieldNameReceiverSyntax: MemberReceiverSyntax {

    let context: SourceFileContext
    let grammar: MemberCallGrammar

    func receiver(_ node: Node) -> MemberReceiver? {
        if let selfNodeType = grammar.selfNodeType, node.nodeType == selfNodeType {
            return .selfExpression
        }
        if node.nodeType == "identifier" {
            let text = node.text(in: context)
            return text == grammar.selfIdentifier ? .selfExpression : .name(text)
        }
        guard node.nodeType == grammar.memberAccessType,
              let object = node.child(byFieldName: "object"),
              let member = node.child(byFieldName: grammar.memberField)
        else { return nil }
        return .memberAccess(object: object, hop: member.text(in: context))
    }
}

// MARK: - MemberCallResolver

/// The receiver decision tree every field-name-and-chain grammar shares: `this.method()` →
/// unqualified self-call; `receiver.method()` / `this.prop.method()` → resolved against the scope; a
/// deeper chain whose head resolves but whose hop doesn't → deferred `.propertyChain`.
///
/// Grammar-specific call-node unwrapping stays with the caller — `receiver` arrives unwrapped.
public struct MemberCallResolver {

    private let syntax: any MemberReceiverSyntax

    public init(syntax: any MemberReceiverSyntax) {
        self.syntax = syntax
    }

    /// Field-name grammars get the shared decomposition rather than writing one.
    public init(context: SourceFileContext, grammar: MemberCallGrammar) {
        self.init(syntax: FieldNameReceiverSyntax(context: context, grammar: grammar))
    }

    public func callSite(
        receiver: Node,
        methodName: String,
        scope: CallSiteScope,
        location: SourceLocation?
    ) -> CallSite? {
        guard let shape = syntax.receiver(receiver) else { return nil }
        return callSite(receiver: shape, methodName: methodName, scope: scope, location: location)
    }

    /// The entry point for a grammar that flattens a call into siblings, where the receiver is not a
    /// single node the syntax could decompose on its own.
    public func callSite(
        receiver: MemberReceiver,
        methodName: String,
        scope: CallSiteScope,
        location: SourceLocation?
    ) -> CallSite? {
        switch receiver {
        case .selfExpression:
            return CallSite(receiver: .selfDispatch, methodName: methodName, location: location)
        case .name(let name):
            return scope.resolvedCallSite(receiverName: name, methodName: methodName, location: location)
        case .memberAccess(let object, let hop):
            return chainedCallSite(
                object: object, hop: hop, methodName: methodName, scope: scope, location: location
            )
        }
    }

    /// A chain off `this` is just a call on that property; a chain off a resolvable head defers the
    /// hop to the post-merge pass. Anything deeper than one hop stays dropped.
    private func chainedCallSite(
        object: Node,
        hop: String,
        methodName: String,
        scope: CallSiteScope,
        location: SourceLocation?
    ) -> CallSite? {
        switch syntax.receiver(object) {
        case .selfExpression:
            return scope.resolvedCallSite(receiverName: hop, methodName: methodName, location: location)
        case .name(let headName):
            let headType = scope.knownProperties[headName]
                ?? (scope.knownTypeNames.contains(headName) ? headName : nil)
            guard let headType else { return nil }
            return CallSite(
                receiver: .propertyChain(headTypeName: headType, hops: [hop]),
                methodName: methodName, location: location
            )
        case .memberAccess, nil:
            return nil
        }
    }
}

/// The grammar node types a language uses for member-call receiver resolution.
public struct MemberCallGrammar: Sendable {
    /// The node type of a `this`/`self` expression (e.g. `"this"`), where the grammar has a distinct
    /// one.
    public let selfNodeType: String?
    /// The identifier text naming the enclosing instance, where the grammar spells it as a plain
    /// identifier instead (Python's `self`).
    public let selfIdentifier: String?
    /// The node type of a `<object>.<member>` access (e.g. `"field_access"`).
    public let memberAccessType: String
    /// The field name holding the member in that access (e.g. `"field"`).
    public let memberField: String

    public init(
        selfNodeType: String? = nil,
        selfIdentifier: String? = nil,
        memberAccessType: String,
        memberField: String
    ) {
        self.selfNodeType = selfNodeType
        self.selfIdentifier = selfIdentifier
        self.memberAccessType = memberAccessType
        self.memberField = memberField
    }
}
