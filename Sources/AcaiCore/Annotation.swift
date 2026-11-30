/// One annotation, attribute or decorator as the model stores it: the bare marker name, with any
/// argument text kept beside it. Every parser reduces its language's spelling (`@Entity(name = "x")`,
/// `@JsonKey(name: 'id')`, `dataclass`) to this one shape, so the same marker reads the same in
/// every output whatever language it came from.
public struct Annotation: Codable, Equatable, Hashable, Sendable {
    /// The marker's simple name: no leading `@`, no argument list, no package qualifier.
    public var name: String
    /// The argument list as written, without its enclosing parentheses. `nil` when the source
    /// writes none, or writes an empty pair.
    public var arguments: String?

    public init(name: String, arguments: String? = nil) {
        self.name = name
        self.arguments = arguments
    }

    /// Reduces one annotation as the source spells it — the single place a raw spelling becomes a
    /// stored annotation.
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

    /// The form ``EntryPointMarkers``, ``LanguageConfiguration/annotationStereotypes`` and a quality
    /// selector's annotation facet are keyed on.
    public var matchKey: String { name.lowercased() }
}
