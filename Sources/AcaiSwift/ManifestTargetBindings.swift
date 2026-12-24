import SwiftSyntax

struct ManifestTargetBindings {

    enum Value {
        case elements([ExprSyntax])
        case unfollowed(reason: String)
    }

    private var values: [String: Value] = [:]
    private var unfollowedNames: [String: String]

    init(
        _ file: SourceFileSyntax,
        packageCall: FunctionCallExprSyntax,
        targets: ExprSyntax,
        unfollowedNames: [String: String]
    ) {
        self.unfollowedNames = unfollowedNames
        var ordered: [FollowedStatement] = []
        for item in file.statements {
            let isPackageStatement = item.range.contains(packageCall.position)
            let statements = isPackageStatement ? nil : item.item.followedStatements
            let consumed = isPackageStatement
                ? targets.followedReferences
                : statements?.reduce(into: Set<SyntaxIdentifier>()) { $0.formUnion($1.consumed) } ?? []
            markUnfollowed(ManifestNames(item).references.filter { !consumed.contains($0.id) }, in: item)
            if item.endPosition <= packageCall.position { ordered += statements ?? [] }
        }
        for statement in ordered {
            apply(statement)
        }
    }

    func elements(of expression: ExprSyntax) -> Value {
        if let array = expression.as(ArrayExprSyntax.self) {
            return .elements(array.elements.map(\.expression))
        }
        if let sequence = expression.as(SequenceExprSyntax.self) {
            return concatenation(of: Array(sequence.elements))
        }
        if let call = expression.as(FunctionCallExprSyntax.self), call.isEmptyArrayInitializer {
            return .elements([])
        }
        if let name = expression.as(DeclReferenceExprSyntax.self)?.baseName.text {
            return value(of: name)
        }
        return .unfollowed(
            reason: "`\(expression.excerpt)` is not a literal array, a `+` of arrays, or a `let`/`var` binding"
        )
    }

    private func value(of name: String) -> Value {
        if let reason = unfollowedNames[name] { return .unfollowed(reason: reason) }
        return values[name]
            ?? .unfollowed(reason: "no top-level `let` or `var` before `Package(…)` binds `\(name)`")
    }

    private func concatenation(of parts: [ExprSyntax]) -> Value {
        if parts.count == 1 { return elements(of: parts[0]) }
        var resolved: [ExprSyntax] = []
        for (index, part) in parts.enumerated() {
            guard index.isMultiple(of: 2) else {
                guard part.as(BinaryOperatorExprSyntax.self)?.operator.text == "+" else {
                    return .unfollowed(reason: "target lists are combined with `\(part.excerpt)`, not `+`")
                }
                continue
            }
            switch elements(of: part) {
            case .elements(let operand):
                resolved += operand
            case .unfollowed(let reason):
                return .unfollowed(reason: reason)
            }
        }
        guard !parts.count.isMultiple(of: 2) else {
            return .unfollowed(reason: "a target list ends in a dangling operator")
        }
        return .elements(resolved)
    }

    private mutating func markUnfollowed(_ references: [DeclReferenceExprSyntax], in item: CodeBlockItemSyntax) {
        for reference in references {
            let name = reference.baseName.text
            guard unfollowedNames[name] == nil else { continue }
            unfollowedNames[name] = "`\(name)` is used in `\(item.excerpt)`, which the reader does not follow"
        }
    }

    private mutating func apply(_ statement: FollowedStatement) {
        let name = statement.name
        switch statement.operation {
        case .declaration:
            values[name] = .unfollowed(reason: "`\(name)` is declared without a value")
        case .assignment:
            values[name] = concatenation(of: statement.operands)
        case .appendingContents:
            values[name] = value(of: name).appending(concatenation(of: statement.operands))
        case .appendingElement:
            values[name] = value(of: name).appending(.elements(statement.operands))
        }
    }
}

extension ManifestTargetBindings.Value {
    fileprivate func appending(_ other: Self) -> Self {
        guard case .elements(let existing) = self else { return self }
        guard case .elements(let added) = other else { return other }
        return .elements(existing + added)
    }
}

private struct FollowedStatement {
    enum Operation {
        case declaration
        case assignment
        case appendingContents
        case appendingElement
    }

    var name: String
    var operation: Operation
    var operands: [ExprSyntax]
    var consumed: Set<SyntaxIdentifier>

    init(name: String, operation: Operation, operands: [ExprSyntax], consumed: Set<SyntaxIdentifier>) {
        self.name = name
        self.operation = operation
        self.operands = operands
        self.consumed = consumed
    }

    init?(assignment sequence: SequenceExprSyntax) {
        let parts = Array(sequence.elements)
        guard parts.count >= 3, let target = parts[0].as(DeclReferenceExprSyntax.self) else { return nil }
        let appends = parts[1].as(BinaryOperatorExprSyntax.self)?.operator.text == "+="
        guard appends || parts[1].is(AssignmentExprSyntax.self) else { return nil }
        let operands = Array(parts[2...])
        self.init(
            name: target.baseName.text,
            operation: appends ? .appendingContents : .assignment,
            operands: operands,
            consumed: operands.followedReferences.union([target.id])
        )
    }

    init?(append call: FunctionCallExprSyntax) {
        guard let callee = call.calledExpression.as(MemberAccessExprSyntax.self),
              callee.declName.baseName.text == "append",
              let target = callee.base?.as(DeclReferenceExprSyntax.self),
              call.trailingClosure == nil,
              let argument = call.arguments.first, call.arguments.count == 1 else { return nil }
        let name = target.baseName.text
        switch argument.label?.text {
        case nil:
            self.init(name: name, operation: .appendingElement, operands: [argument.expression], consumed: [target.id])
        case "contentsOf":
            let operands = [argument.expression]
            self.init(
                name: name, operation: .appendingContents, operands: operands,
                consumed: operands.followedReferences.union([target.id])
            )
        default:
            return nil
        }
    }
}

extension CodeBlockItemSyntax.Item {
    fileprivate var followedStatements: [FollowedStatement]? {
        switch self {
        case .decl(let declaration):
            return declaration.as(VariableDeclSyntax.self)?.followedStatements
        case .expr(let expression):
            if let sequence = expression.as(SequenceExprSyntax.self) {
                return FollowedStatement(assignment: sequence).map { [$0] }
            }
            return expression.as(FunctionCallExprSyntax.self).flatMap(FollowedStatement.init(append:)).map { [$0] }
        case .stmt:
            return nil
        }
    }
}

extension VariableDeclSyntax {
    fileprivate var followedStatements: [FollowedStatement]? {
        var statements: [FollowedStatement] = []
        for binding in bindings {
            guard let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
                  binding.accessorBlock == nil else { return nil }
            guard let value = binding.initializer?.value else {
                statements.append(FollowedStatement(name: name, operation: .declaration, operands: [], consumed: []))
                continue
            }
            statements.append(
                FollowedStatement(
                    name: name, operation: .assignment, operands: [value], consumed: value.followedReferences
                )
            )
        }
        return statements
    }
}

struct ManifestNames {
    let references: [DeclReferenceExprSyntax]
    let declared: [String]

    init(_ node: some SyntaxProtocol) {
        let collector = ManifestNameCollector(viewMode: .sourceAccurate)
        collector.walk(node)
        references = collector.references
        declared = collector.declared
    }

    var all: Set<String> {
        Set(references.map(\.baseName.text) + declared)
    }
}

private final class ManifestNameCollector: SyntaxVisitor {
    private(set) var references: [DeclReferenceExprSyntax] = []
    private(set) var declared: [String] = []

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        let isMemberName = node.parent?.as(MemberAccessExprSyntax.self)?.declName.id == node.id
        if !isMemberName { references.append(node) }
        return .visitChildren
    }

    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        declared.append(node.identifier.text)
        return .visitChildren
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        declared.append(node.name.text)
        return .visitChildren
    }
}

extension Sequence where Element == ExprSyntax {
    fileprivate var followedReferences: Set<SyntaxIdentifier> {
        reduce(into: []) { $0.formUnion($1.followedReferences) }
    }
}

extension ExprSyntax {
    fileprivate var followedReferences: Set<SyntaxIdentifier> {
        if let reference = self.as(DeclReferenceExprSyntax.self) { return [reference.id] }
        return self.as(SequenceExprSyntax.self).map { Array($0.elements).followedReferences } ?? []
    }
}

extension FunctionCallExprSyntax {
    fileprivate var isEmptyArrayInitializer: Bool {
        guard arguments.isEmpty, trailingClosure == nil else { return false }
        if calledExpression.is(ArrayExprSyntax.self) { return true }
        let specialization = calledExpression.as(GenericSpecializationExprSyntax.self)?.expression
        let callee = specialization ?? calledExpression
        return callee.as(DeclReferenceExprSyntax.self)?.baseName.text == "Array"
    }
}

extension SyntaxProtocol {
    var excerpt: String {
        let firstLine = trimmedDescription.prefix { !$0.isNewline }
        return firstLine.count > 60 ? "\(firstLine.prefix(59))…" : String(firstLine)
    }
}
