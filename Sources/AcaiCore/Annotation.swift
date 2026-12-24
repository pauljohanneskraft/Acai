/// An annotation, attribute or decorator, stored the same way in every language.
public struct Annotation: Codable, Equatable, Hashable, Sendable {
    /// The marker's simple name: no leading `@`, no argument list, no package qualifier.
    public var name: String
    /// The argument list as written, without its parentheses; `nil` for none or `()`.
    public var arguments: String?

    public init(name: String, arguments: String? = nil) {
        self.name = name
        self.arguments = arguments
    }

    public var matchKey: String { name.lowercased() }
}
