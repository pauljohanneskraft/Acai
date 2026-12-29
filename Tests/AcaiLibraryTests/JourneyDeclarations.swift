import SwiftParser
import SwiftSyntax

/// The test methods a UI journey source declares: XCTest's `func test…()` and Swift Testing's `@Test`.
struct JourneyDeclarations {
    let names: [String]

    init(source: String) {
        let visitor = JourneyDeclarationVisitor(viewMode: .sourceAccurate)
        visitor.walk(Parser.parse(source: source))
        names = visitor.names
    }
}

private final class JourneyDeclarationVisitor: SyntaxVisitor {
    private(set) var names: [String] = []

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        if node.isSwiftTestingTest || node.isXCTestMethod {
            names.append(node.name.text)
        }
        return .skipChildren
    }
}

extension FunctionDeclSyntax {
    fileprivate var isSwiftTestingTest: Bool {
        attributes.contains {
            let name = $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription
            return name == "Test" || name == "Testing.Test"
        }
    }

    /// XCTest finds instance methods visible to Objective-C that take nothing and are named `test…`.
    fileprivate var isXCTestMethod: Bool {
        let hiding: Set<Keyword> = [.private, .fileprivate, .static, .class]
        return name.text.hasPrefix("test")
            && signature.parameterClause.parameters.isEmpty
            && !modifiers.contains { modifier in hiding.contains { modifier.name.tokenKind == .keyword($0) } }
    }
}
