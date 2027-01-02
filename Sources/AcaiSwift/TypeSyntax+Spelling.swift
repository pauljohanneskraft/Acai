import SwiftSyntax

extension TypeSyntaxProtocol {
    /// The type as written, on one line and without comments.
    var singleLineSpelling: String {
        var spelling = ""
        var previous: TokenSyntax?
        for token in tokens(viewMode: .sourceAccurate) {
            if let previous, token.isSpaced(from: previous) { spelling += " " }
            spelling += token.text
            previous = token
        }
        return spelling
    }
}

private extension TokenSyntax {
    func isSpaced(from previous: TokenSyntax) -> Bool {
        guard !previous.trailingTrivia.isEmpty || !leadingTrivia.isEmpty else { return false }
        return !previous.opensBracket && !closesBracket
    }

    var opensBracket: Bool {
        [.leftParen, .leftSquare, .leftAngle].contains(tokenKind)
    }

    var closesBracket: Bool {
        [.rightParen, .rightSquare, .rightAngle].contains(tokenKind)
    }
}
