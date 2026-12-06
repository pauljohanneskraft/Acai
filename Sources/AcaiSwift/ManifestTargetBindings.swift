import SwiftSyntax

/// The file-scope array bindings a `targets:` argument can name, resolved by reading the manifest's
/// top-level statements in the order Swift would run them.
///
/// `let` and `var` are both followed, through `=`, `+=`, `.append(_:)` and `.append(contentsOf:)`.
/// A binding touched in a way the reader cannot follow — mutated inside a loop, a condition or a
/// closure, passed `inout`, or reordered by `sort()` — becomes ``Value/unresolvable``, which leaves
/// the manifest incomplete rather than half-read.
struct ManifestTargetBindings {

    enum Value {
        case elements([ExprSyntax])
        case unresolvable
    }

    private var values: [String: Value] = [:]

    /// Interprets the statements that run before `boundary`, the position of the `Package(…)` call.
    /// `Package(targets:)` takes the array by value, so anything after it cannot change the layout.
    init(_ file: SourceFileSyntax, before boundary: AbsolutePosition) {
        var interpreted: Set<SyntaxIdentifier> = []
        for item in file.statements where item.endPosition <= boundary {
            apply(item.item, interpreted: &interpreted)
        }
        let scanner = BindingMutationScanner(viewMode: .sourceAccurate, boundary: boundary)
        scanner.walk(file)
        for mutation in scanner.mutations where !interpreted.contains(mutation.statement) {
            if values[mutation.name] != nil { values[mutation.name] = .unresolvable }
        }
    }

    /// The target expressions an argument stands for: a literal array, an empty-array initializer,
    /// a `+` chain of either, or a binding holding one. Nil when any link is something the reader
    /// cannot follow.
    func elements(of expression: ExprSyntax) -> [ExprSyntax]? {
        if let array = expression.as(ArrayExprSyntax.self) {
            return array.elements.map(\.expression)
        }
        if let sequence = expression.as(SequenceExprSyntax.self) {
            return concatenation(of: sequence)
        }
        if let call = expression.as(FunctionCallExprSyntax.self) {
            return call.isEmptyArrayInitializer ? [] : nil
        }
        guard let name = expression.as(DeclReferenceExprSyntax.self)?.baseName.text,
              case .elements(let bound) = values[name] else { return nil }
        return bound
    }

    /// An unfolded `a + b + c`: operands at the even positions, `+` at the odd ones.
    private func concatenation(of sequence: SequenceExprSyntax) -> [ExprSyntax]? {
        guard !sequence.elements.count.isMultiple(of: 2) else { return nil }
        var resolved: [ExprSyntax] = []
        for (index, element) in sequence.elements.enumerated() {
            guard index.isMultiple(of: 2) else {
                guard element.as(BinaryOperatorExprSyntax.self)?.operator.text == "+" else { return nil }
                continue
            }
            guard let operand = elements(of: element) else { return nil }
            resolved.append(contentsOf: operand)
        }
        return resolved
    }

    private mutating func apply(_ item: CodeBlockItemSyntax.Item, interpreted: inout Set<SyntaxIdentifier>) {
        switch item {
        case .decl(let declaration):
            guard let variable = declaration.as(VariableDeclSyntax.self) else { return }
            bind(variable)
        case .expr(let expression):
            if let sequence = expression.as(SequenceExprSyntax.self) {
                applyAssignment(sequence, interpreted: &interpreted)
            } else if let call = expression.as(FunctionCallExprSyntax.self) {
                applyAppend(call, interpreted: &interpreted)
            }
        case .stmt:
            return
        }
    }

    private mutating func bind(_ variable: VariableDeclSyntax) {
        for binding in variable.bindings {
            guard let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else { continue }
            guard let value = binding.initializer?.value else {
                values[name] = .unresolvable
                continue
            }
            values[name] = elements(of: value).map(Value.elements) ?? .unresolvable
        }
    }

    /// `name = …` and `name += …` at file scope, where `name` is a binding the reader follows.
    private mutating func applyAssignment(
        _ sequence: SequenceExprSyntax,
        interpreted: inout Set<SyntaxIdentifier>
    ) {
        let parts = Array(sequence.elements)
        guard parts.count >= 3, let name = parts[0].as(DeclReferenceExprSyntax.self)?.baseName.text else { return }
        let appends = parts[1].as(BinaryOperatorExprSyntax.self)?.operator.text == "+="
        guard appends || parts[1].is(AssignmentExprSyntax.self) else { return }
        interpreted.insert(Syntax(sequence).id)
        guard let added = elements(ofRightHandSide: parts[2...]) else {
            values[name] = .unresolvable
            return
        }
        guard appends else {
            values[name] = .elements(added)
            return
        }
        guard case .elements(let existing) = values[name] else {
            values[name] = .unresolvable
            return
        }
        values[name] = .elements(existing + added)
    }

    /// The operands after an assignment operator, which a parsed sequence leaves flat: `a = b + c`
    /// arrives as five elements rather than a name, an operator and one nested sequence.
    private func elements(ofRightHandSide operands: ArraySlice<ExprSyntax>) -> [ExprSyntax]? {
        guard operands.count > 1 else { return operands.first.flatMap(elements(of:)) }
        return concatenation(of: SequenceExprSyntax(elements: ExprListSyntax(operands)))
    }

    /// `name.append(element)` and `name.append(contentsOf: others)` at file scope.
    private mutating func applyAppend(
        _ call: FunctionCallExprSyntax,
        interpreted: inout Set<SyntaxIdentifier>
    ) {
        guard let callee = call.calledExpression.as(MemberAccessExprSyntax.self),
              callee.declName.baseName.text == "append",
              let name = callee.base?.as(DeclReferenceExprSyntax.self)?.baseName.text,
              let argument = call.arguments.first, call.arguments.count == 1 else { return }
        interpreted.insert(Syntax(call).id)
        guard case .elements(let existing) = values[name] else {
            values[name] = .unresolvable
            return
        }
        switch argument.label?.text {
        case nil:
            values[name] = .elements(existing + [argument.expression])
        case "contentsOf":
            values[name] = elements(of: argument.expression)
                .map { Value.elements(existing + $0) } ?? .unresolvable
        default:
            values[name] = .unresolvable
        }
    }
}

extension FunctionCallExprSyntax {
    /// `[Target]()` or `Array<Target>()`, the two spellings of an empty list a manifest appends to.
    fileprivate var isEmptyArrayInitializer: Bool {
        guard arguments.isEmpty, trailingClosure == nil else { return false }
        if calledExpression.is(ArrayExprSyntax.self) { return true }
        let specialization = calledExpression.as(GenericSpecializationExprSyntax.self)?.expression
        let callee = specialization ?? calledExpression
        return callee.as(DeclReferenceExprSyntax.self)?.baseName.text == "Array"
    }
}

/// Every place a file-scope binding is written to before the `Package(…)` call, so that a write the
/// ordered reading above does not account for can mark its binding unresolvable.
private final class BindingMutationScanner: SyntaxVisitor {
    struct Mutation {
        var name: String
        /// The statement the write belongs to, matched against the ones read in order.
        var statement: SyntaxIdentifier
    }

    private(set) var mutations: [Mutation] = []
    private let boundary: AbsolutePosition

    private let mutatingMethods: Set<String> = [
        "append", "insert", "remove", "removeAll", "removeFirst", "removeLast", "removeSubrange",
        "replaceSubrange", "popLast", "sort", "reverse", "shuffle", "swapAt",
        "withUnsafeMutableBufferPointer"
    ]

    init(viewMode: SyntaxTreeViewMode, boundary: AbsolutePosition) {
        self.boundary = boundary
        super.init(viewMode: viewMode)
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if node.endPosition <= boundary,
           let callee = node.calledExpression.as(MemberAccessExprSyntax.self),
           mutatingMethods.contains(callee.declName.baseName.text),
           let name = callee.base?.as(DeclReferenceExprSyntax.self)?.baseName.text {
            mutations.append(Mutation(name: name, statement: Syntax(node).id))
        }
        return .visitChildren
    }

    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        guard node.endPosition <= boundary else { return .visitChildren }
        let parts = Array(node.elements)
        for (index, part) in parts.enumerated().dropFirst() where part.isAssignment {
            guard let name = parts[index - 1].as(DeclReferenceExprSyntax.self)?.baseName.text else { continue }
            mutations.append(Mutation(name: name, statement: Syntax(node).id))
        }
        return .visitChildren
    }

    override func visit(_ node: InOutExprSyntax) -> SyntaxVisitorContinueKind {
        if node.endPosition <= boundary,
           let name = node.expression.as(DeclReferenceExprSyntax.self)?.baseName.text {
            mutations.append(Mutation(name: name, statement: Syntax(node).id))
        }
        return .visitChildren
    }
}
