/// One annotation, attribute or decorator in the one shape every parser reduces its language's spelling to.
public struct Annotation: Codable, Equatable, Hashable, Sendable {
    /// The marker's simple name: no leading `@`, no argument list, no package qualifier.
    public var name: String
    /// The argument list as written, without its parentheses; `nil` when the source writes none or an empty pair.
    public var arguments: String?

    public init(name: String, arguments: String? = nil) {
        self.name = name
        self.arguments = arguments
    }

    /// The one place a raw spelling becomes a stored annotation.
    public init(source: String) {
        var text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("@") { text.removeFirst() }

        var arguments: String?
        if let open = text.firstIndex(of: "(") {
            var list = String(text[text.index(after: open)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if list.hasSuffix(")") { list.removeLast() }
            list = list.trimmingCharacters(in: .whitespacesAndNewlines)
            arguments = list.isEmpty ? nil : list
            text = String(text[..<open])
        }

        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dot = name.lastIndex(of: ".") { name = String(name[name.index(after: dot)...]) }
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.arguments = arguments
    }

    /// The form entry-point markers, annotation stereotypes and a selector's annotation facet are keyed on.
    public var matchKey: String { name.lowercased() }
}
