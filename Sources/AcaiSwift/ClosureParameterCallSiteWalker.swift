import SwiftSyntax
import AcaiCore

/// Collects the calls made through an iteration closure's single parameter, typed by its caller.
final class ClosureParameterCallSiteWalker: SyntaxVisitor {
    private let parameterName: String
    private let elementReceiver: CallReceiver
    private let sourceLocations: SourceLocationResolver
    private var rootID: SyntaxIdentifier?
    private(set) var collected: [CallSite] = []

    init(parameterName: String, elementReceiver: CallReceiver, sourceLocations: SourceLocationResolver) {
        self.parameterName = parameterName
        self.elementReceiver = elementReceiver
        self.sourceLocations = sourceLocations
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        guard let rootID else {
            rootID = node.id
            return .visitChildren
        }
        return node.id != rootID && rebindsParameter(node) ? .skipChildren : .visitChildren
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        guard let memberAccess = node.calledExpression.as(MemberAccessExprSyntax.self),
              memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == parameterName
        else { return .visitChildren }
        collected.append(CallSite(
            receiver: elementReceiver,
            methodName: memberAccess.declName.baseName.text,
            location: sourceLocations.sourceLocation(of: node),
            arguments: node.callSiteArguments
        ))
        return .visitChildren
    }

    /// A nested closure takes `$0` over, and a named parameter when its own signature declares it.
    private func rebindsParameter(_ closure: ClosureExprSyntax) -> Bool {
        guard !parameterName.hasPrefix("$") else { return true }
        guard let signature = closure.signature else { return false }
        return DeclaredNames(in: signature).names.contains(parameterName)
    }
}
