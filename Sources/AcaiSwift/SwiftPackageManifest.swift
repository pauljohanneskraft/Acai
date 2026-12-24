import SwiftIfConfig
import SwiftSyntax
import SwiftParser

/// Half a target list looks exactly like a small package, so an unfollowed manifest sets ``incompleteReason``.
struct SwiftPackageManifest: Sendable {

    struct Target: Equatable, Sendable {
        enum Kind: Sendable {
            case regular
            case test

            /// SwiftPM's predefined directories for the kind, searched in order when the target
            /// declares no `path`.
            var defaultDirectories: [String] {
                switch self {
                case .regular:
                    ["Sources", "Source", "src", "srcs"]
                case .test:
                    ["Tests", "Sources", "Source", "src", "srcs"]
                }
            }

            var flatLayoutDirectories: [String] {
                self == .test ? ["Tests"] : defaultDirectories
            }
        }

        var name: String
        var kind: Kind
        var path: String?
        var exclude: [String]
        /// Subpaths the target restricts itself to; `nil` means the whole target directory.
        var sources: [String]?
        /// Paths declared as `resources:`. SwiftPM copies or processes these rather than compiling
        /// them, so any source file below one belongs to no target.
        var resources: [String]
    }

    private(set) var targets: [Target] = []
    private(set) var incompleteReason: String?

    /// Target kinds that contribute no Swift source of the package's own: prebuilt binaries, system
    /// libraries, and build-tool plugins. Skipping them is not a reason to distrust the manifest.
    private let sourcelessFactories: Set<String> = ["binaryTarget", "systemLibrary", "plugin"]

    init(source: String) {
        read(Parser.parse(source: source))
    }

    private mutating func read(_ parsed: SourceFileSyntax) {
        let conditions = UnsettledConditionFinder(viewMode: .sourceAccurate)
        conditions.walk(parsed)
        if let reason = conditions.packageCallReason {
            incompleteReason = reason
            return
        }
        guard let file = parsed.removingInactive(in: ManifestBuildConfiguration()).result.as(SourceFileSyntax.self)
        else {
            incompleteReason = "the manifest is not a source file once its inactive `#if` branches are removed"
            return
        }
        let finder = PackageCallFinder(viewMode: .sourceAccurate)
        finder.walk(file)
        guard finder.callCount == 1 else {
            incompleteReason = finder.callCount == 0
                ? "no Package(...) initializer found"
                : "more than one Package(...) initializer"
            return
        }
        guard let argument = finder.targetsArgument, let packageCall = finder.packageCall else {
            incompleteReason = "the Package(...) initializer declares no targets"
            return
        }
        let bindings = ManifestTargetBindings(
            file, packageCall: packageCall, targets: argument, unfollowedNames: conditions.unfollowedNames
        )
        let elements: [ExprSyntax]
        switch bindings.elements(of: argument) {
        case .elements(let resolved):
            elements = resolved
        case .unfollowed(let reason):
            incompleteReason = reason
            return
        }
        if let change = finder.layoutChange {
            incompleteReason = "`\(change)` changes the target layout, which the reader does not follow"
            return
        }
        for element in elements {
            read(element)
            if incompleteReason != nil { return }
        }
    }

    private mutating func read(_ element: ExprSyntax) {
        guard let call = element.as(FunctionCallExprSyntax.self),
              let callee = call.calledExpression.as(MemberAccessExprSyntax.self),
              callee.base == nil else {
            incompleteReason = "a target is built by something other than a `.target(…)` call"
            return
        }
        let name = callee.declName.baseName.text
        guard let kind = Target.Kind(targetFactory: name) else {
            if !sourcelessFactories.contains(name) {
                incompleteReason = "unrecognised target kind `.\(name)`"
            }
            return
        }
        guard let target = Target(call: call, kind: kind) else {
            incompleteReason = "a `.\(name)(…)` argument is computed rather than literal"
            return
        }
        targets.append(target)
    }
}

// MARK: - Reading One Target

extension SwiftPackageManifest.Target.Kind {
    init?(targetFactory name: String) {
        switch name {
        case "target", "executableTarget", "macro":
            self = .regular
        case "testTarget":
            self = .test
        default:
            return nil
        }
    }
}

extension SwiftPackageManifest.Target {
    /// Nil when the call names no literal target, or when any argument that matters to discovery is
    /// present but computed.
    init?(call: FunctionCallExprSyntax, kind: Kind) {
        var arguments = LiteralArguments(call.arguments)
        let name = arguments.string("name")
        let path = arguments.string("path")
        let exclude = arguments.strings("exclude")
        let sources = arguments.strings("sources")
        let resources = arguments.resourcePaths("resources")
        guard !arguments.sawComputedValue, let name else { return nil }
        self.init(
            name: name, kind: kind, path: path,
            exclude: exclude ?? [], sources: sources, resources: resources ?? []
        )
    }
}

/// Reads string and `[String]` arguments off a call, recording whether any of the ones asked for was
/// present but not a literal — the signal that the manifest cannot be trusted to describe its own
/// layout.
private struct LiteralArguments {
    private let arguments: LabeledExprListSyntax
    private(set) var sawComputedValue = false

    init(_ arguments: LabeledExprListSyntax) {
        self.arguments = arguments
    }

    mutating func string(_ label: String) -> String? {
        guard let expression = arguments.first(where: { $0.label?.text == label })?.expression else {
            return nil
        }
        guard let value = expression.as(StringLiteralExprSyntax.self)?.literalValue else {
            sawComputedValue = true
            return nil
        }
        return value
    }

    mutating func strings(_ label: String) -> [String]? {
        guard let expression = arguments.first(where: { $0.label?.text == label })?.expression else {
            return nil
        }
        guard let elements = expression.as(ArrayExprSyntax.self)?.elements else {
            sawComputedValue = true
            return nil
        }
        let values = elements.compactMap { $0.expression.as(StringLiteralExprSyntax.self)?.literalValue }
        guard values.count == elements.count else {
            sawComputedValue = true
            return nil
        }
        return values
    }

    /// The paths of a `resources:` array of `.copy`/`.process`/`.embedInCode` rules.
    mutating func resourcePaths(_ label: String) -> [String]? {
        guard let expression = arguments.first(where: { $0.label?.text == label })?.expression else {
            return nil
        }
        guard let elements = expression.as(ArrayExprSyntax.self)?.elements else {
            sawComputedValue = true
            return nil
        }
        let values = elements.compactMap { $0.expression.resourceRulePath }
        guard values.count == elements.count else {
            sawComputedValue = true
            return nil
        }
        return values
    }
}

extension StringLiteralExprSyntax {
    /// The literal's text, or nil when it interpolates or is a multi-segment literal.
    fileprivate var literalValue: String? {
        guard segments.count == 1, case .stringSegment(let segment) = segments.first else { return nil }
        return segment.content.text
    }
}

// MARK: - Locating the Package Initializer

private final class PackageCallFinder: SyntaxVisitor {
    private(set) var targetsArgument: ExprSyntax?
    private(set) var packageCall: FunctionCallExprSyntax?
    private(set) var callCount = 0
    private(set) var layoutChange: String?

    private let layoutMembers: Set<String> = ["targets", "name", "path", "exclude", "sources", "resources"]
    private let mutatingCalls: Set<String> = ["append", "insert", "remove", "removeAll", "removeFirst", "removeLast"]

    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        let elements = Array(node.elements)
        for (index, element) in elements.enumerated().dropFirst() where element.isAssignment {
            if reachesLayout(elements[index - 1]) { layoutChange = layoutChange ?? node.excerpt }
        }
        return .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if let callee = node.calledExpression.as(MemberAccessExprSyntax.self),
           mutatingCalls.contains(callee.declName.baseName.text),
           let base = callee.base, reachesLayout(base) {
            layoutChange = layoutChange ?? node.excerpt
        }
        guard node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text == "Package" else {
            return .visitChildren
        }
        callCount += 1
        packageCall = node
        targetsArgument = node.arguments.first { $0.label?.text == "targets" }?.expression
        return .skipChildren
    }

    private func reachesLayout(_ expression: ExprSyntax) -> Bool {
        if let access = expression.as(MemberAccessExprSyntax.self), let base = access.base {
            return layoutMembers.contains(access.declName.baseName.text) || reachesLayout(base)
        }
        if let subscripted = expression.as(SubscriptCallExprSyntax.self) {
            return reachesLayout(subscripted.calledExpression)
        }
        if let unwrapped = expression.as(ForceUnwrapExprSyntax.self) { return reachesLayout(unwrapped.expression) }
        if let chained = expression.as(OptionalChainingExprSyntax.self) { return reachesLayout(chained.expression) }
        return false
    }
}

extension ExprSyntax {
    /// `=` or a compound assignment such as `+=`, as it appears in an unfolded sequence expression.
    var isAssignment: Bool {
        if self.is(AssignmentExprSyntax.self) { return true }
        guard let text = self.as(BinaryOperatorExprSyntax.self)?.operator.text else { return false }
        return text.hasSuffix("=") && !["==", "!=", "<=", ">=", "==="].contains(text)
    }

    /// The literal path of a `.copy("…")`, `.process("…")` or `.embedInCode("…")` resource rule.
    fileprivate var resourceRulePath: String? {
        guard let call = self.as(FunctionCallExprSyntax.self),
              let callee = call.calledExpression.as(MemberAccessExprSyntax.self),
              callee.base == nil,
              ["copy", "process", "embedInCode"].contains(callee.declName.baseName.text),
              let first = call.arguments.first, first.label == nil else { return nil }
        return first.expression.as(StringLiteralExprSyntax.self)?.literalValue
    }
}
