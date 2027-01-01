import SwiftOperators
import SwiftParser
import SwiftSyntax

struct AppStringCall: Sendable {
    /// The helper called, which decides the catalog: `app` or `appModel`.
    let helper: String
    let identifier: String
    let arguments: [String]
}

struct LocalizationSourceScan: Sendable {
    let chromeLiterals: [String]
    /// `Text(verbatim:)` literals carrying a letter outside their interpolations.
    let verbatimLiterals: [String]
    /// `Text(…)` calls that say neither that their content is verbatim nor that it is localized.
    let unmarkedTexts: [String]
    let appCalls: [AppStringCall]

    init(source: String) {
        let visitor = LocalizableCallVisitor()
        visitor.walk(Parser.parse(source: source))
        chromeLiterals = visitor.chromeLiterals
        verbatimLiterals = visitor.verbatimLiterals
        unmarkedTexts = visitor.unmarkedTexts
        appCalls = visitor.appCalls
    }
}

private final class LocalizableCallVisitor: SyntaxVisitor {
    private static let views: Set = [
        "Text", "Label", "Button", "Toggle", "Picker", "TextField", "SecureField", "Section", "Menu", "Link",
        "NavigationLink", "LabeledContent", "DisclosureGroup", "Stepper", "ProgressView", "ContentUnavailableView",
        "TableColumn", "GroupBox"
    ]
    private static let modifiers: Set = [
        "help", "navigationTitle", "accessibilityLabel", "accessibilityHint", "accessibilityValue", "alert",
        "confirmationDialog", "value"
    ]
    private static let textIntentLabels: Set = ["verbatim", "localized", "image"]
    private static let textFormatLabels: Set = ["format", "style"]

    private(set) var chromeLiterals: [String] = []
    private(set) var verbatimLiterals: [String] = []
    private(set) var unmarkedTexts: [String] = []
    private(set) var appCalls: [AppStringCall] = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if let call = node.appStringCall { appCalls.append(call) }
        guard let argument = node.arguments.first, isLocalizablePosition(node.calledExpression) else {
            return .visitChildren
        }
        let literals = argument.expression.folded.possibleLiterals
        switch argument.label?.text {
        case nil:
            chromeLiterals += literals.filter { !$0.isEmptyLiteral }.map(\.constantText)
        case "verbatim":
            verbatimLiterals += literals.map(\.constantText).filter { $0.contains(where: \.isLetter) }
        default:
            break
        }
        if node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text == "Text",
           !declaresTextIntent(node.arguments) {
            unmarkedTexts.append(argument.trimmedDescription)
        }
        return .visitChildren
    }

    private func isLocalizablePosition(_ called: ExprSyntax) -> Bool {
        if let name = called.as(DeclReferenceExprSyntax.self) { return Self.views.contains(name.baseName.text) }
        guard let member = called.as(MemberAccessExprSyntax.self) else { return false }
        return Self.modifiers.contains(member.declName.baseName.text)
    }

    private func declaresTextIntent(_ arguments: LabeledExprListSyntax) -> Bool {
        guard let first = arguments.first else { return true }
        if let label = first.label?.text { return Self.textIntentLabels.contains(label) || hasFormat(arguments) }
        if first.expression.is(StringLiteralExprSyntax.self) { return true }
        if first.expression.as(FunctionCallExprSyntax.self)?.catalogHelper != nil { return true }
        return hasFormat(arguments)
    }

    private func hasFormat(_ arguments: LabeledExprListSyntax) -> Bool {
        arguments.contains { $0.label.map { Self.textFormatLabels.contains($0.text) } ?? false }
    }
}

extension ExprSyntax {
    var folded: ExprSyntax {
        OperatorTable.standardOperators.foldAll(self) { _ in }.as(ExprSyntax.self) ?? self
    }

    /// The literals a folded expression can evaluate to: a call's arguments and a ternary's condition are not.
    var possibleLiterals: [StringLiteralExprSyntax] {
        if let literal = self.as(StringLiteralExprSyntax.self) { return [literal] + literal.interpolatedLiterals }
        if let ternary = self.as(TernaryExprSyntax.self) {
            return ternary.thenExpression.possibleLiterals + ternary.elseExpression.possibleLiterals
        }
        if let infix = self.as(InfixOperatorExprSyntax.self), infix.yieldsAnOperand {
            return infix.leftOperand.possibleLiterals + infix.rightOperand.possibleLiterals
        }
        if let tuple = self.as(TupleExprSyntax.self), tuple.elements.count == 1, let only = tuple.elements.first {
            return only.expression.possibleLiterals
        }
        if let attempt = self.as(TryExprSyntax.self) { return attempt.expression.possibleLiterals }
        if let wait = self.as(AwaitExprSyntax.self) { return wait.expression.possibleLiterals }
        return []
    }
}

extension InfixOperatorExprSyntax {
    var yieldsAnOperand: Bool {
        ["??", "+"].contains(self.operator.as(BinaryOperatorExprSyntax.self)?.operator.text)
    }
}

extension StringLiteralExprSyntax {
    var interpolatedLiterals: [StringLiteralExprSyntax] {
        segments.compactMap { $0.as(ExpressionSegmentSyntax.self) }
            .flatMap { $0.expressions.flatMap { $0.expression.possibleLiterals } }
    }

    /// `""` is the one literal a localizable position may take: it labels an unlabelled control.
    var isEmptyLiteral: Bool { representedLiteralValue?.isEmpty == true }

    /// The part of the literal fixed at the call site, its escapes resolved and its interpolations removed.
    var constantText: String {
        let constant = segments.filter { $0.is(StringSegmentSyntax.self) }
        return with(\.segments, constant).representedLiteralValue ?? ""
    }
}

extension FunctionCallExprSyntax {
    private static let catalogHelpers: Set = ["app", "appModel"]

    var catalogHelper: String? {
        let name = calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
        return name.flatMap { Self.catalogHelpers.contains($0) ? $0 : nil }
    }

    var appStringCall: AppStringCall? {
        guard let helper = catalogHelper,
              let literal = arguments.first?.expression.as(StringLiteralExprSyntax.self) else {
            return nil
        }
        let leading = literal.segments.first?.as(StringSegmentSyntax.self)?.content.text ?? ""
        let arguments = literal.segments.compactMap { $0.as(ExpressionSegmentSyntax.self)?.expressions }
        return AppStringCall(
            helper: helper,
            identifier: String(leading.prefix { $0 != " " }),
            arguments: arguments.map(\.trimmedDescription)
        )
    }
}

struct BareLiteralAudit {
    /// Per file, every accepted bare literal, listed once per occurrence.
    let baseline: [String: [String]]
    let verbatimExceptions: [String: [String: String]]
    let scans: [String: [LocalizationSourceScan]]

    var unexpected: [String] {
        bareLiterals.flatMap { file, literals in
            literals.removingOccurrences(of: baseline[file] ?? []).map { "\(file): \"\($0)\"" }
        }
        .sorted()
    }

    var settled: [String] {
        baseline.flatMap { file, literals in
            literals.removingOccurrences(of: bareLiterals[file] ?? []).map { "\(file): \"\($0)\"" }
        }
        .sorted()
    }

    var staleExceptions: [String] {
        verbatimExceptions.flatMap { file, exceptions in
            let verbatim = Set((scans[file] ?? []).flatMap(\.verbatimLiterals))
            return exceptions.keys.filter { !verbatim.contains($0) }.map { "\(file): \"\($0)\"" }
        }
        .sorted()
    }

    private var bareLiterals: [String: [String]] {
        Dictionary(uniqueKeysWithValues: scans.map { file, fileScans in
            let exceptions = verbatimExceptions[file] ?? [:]
            let literals = fileScans.flatMap { scan in
                scan.chromeLiterals + scan.verbatimLiterals.filter { exceptions[$0] == nil }
            }
            return (file, literals)
        })
    }
}

extension Array where Element: Hashable {
    func removingOccurrences(of other: [Element]) -> [Element] {
        var remaining = Dictionary(other.map { ($0, 1) }, uniquingKeysWith: +)
        return filter { element in
            guard let count = remaining[element], count > 0 else { return true }
            remaining[element] = count - 1
            return false
        }
    }
}
