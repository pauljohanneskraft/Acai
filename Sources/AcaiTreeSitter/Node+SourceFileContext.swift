import Foundation
import AcaiCore

// MARK: - Node text and location (require a SourceFileContext)

extension Node {

    /// The source text covered by this node, whose range counts UTF-16 units; empty if it lies outside the source.
    public func text(in context: SourceFileContext) -> String {
        let units = context.source.utf16
        let nodeRange = range
        guard let start = units.index(units.startIndex, offsetBy: nodeRange.location, limitedBy: units.endIndex),
              let end = units.index(start, offsetBy: nodeRange.length, limitedBy: units.endIndex)
        else { return "" }
        return String(context.source[start..<end])
    }

    public func location(in context: SourceFileContext) -> SourceLocation {
        let point = pointRange.lowerBound
        return SourceLocation(
            filePath: context.fileName,
            line: Int(point.row) + 1,
            column: point.utf16Column + 1,
            endLine: Int(pointRange.upperBound.row) + 1
        )
    }

    // MARK: - Text-dependent child queries

    /// Useful for detecting grammar keywords such as `val`, `var`, `interface` that tree-sitter
    /// represents as anonymous (non-named) nodes.
    public func hasAnonymousChild(_ keyword: String, in context: SourceFileContext) -> Bool {
        children().contains { !$0.isNamed && $0.text(in: context) == keyword }
    }

    public func hasDirectChildText(_ text: String, in context: SourceFileContext) -> Bool {
        children().contains { $0.text(in: context) == text }
    }

    /// `(1, "x")` reads as `1, "x"`; `nil` for an empty list.
    public func argumentListText(in context: SourceFileContext) -> String? {
        let text = text(in: context).trimmingCharacters(in: .whitespacesAndNewlines)
        let unwrapped = text.hasPrefix("(") && text.hasSuffix(")")
            ? String(text.dropFirst().dropLast())
            : text
        let arguments = unwrapped.trimmingCharacters(in: .whitespacesAndNewlines)
        return arguments.isEmpty ? nil : arguments
    }

    /// Every identifier-like name in this subtree, sorted. Over-captures by design; the engine keeps
    /// only names that resolve to a known type.
    public func referencedTypeNames(in context: SourceFileContext) -> [String] {
        var collector = TypeNameCollector()
        collect(with: NodeRoleTable(NodeRoleTypes(includesTypeNames: true)), readingNamesFrom: context) {
            collector.visit($0)
        }
        return collector.sortedNames
    }
}

extension Point {

    /// `column` counts bytes of the UTF-16LE source fed to the grammar, so two bytes are one unit.
    fileprivate var utf16Column: Int { Int(column) / 2 }
}
