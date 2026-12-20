import AcaiCore

extension TypeDeclaration {

    /// Selected by kind; the name only separates the unnamed constructor from named ones.
    func initializers(named name: String) -> [Member] {
        let initializers = members.filter { $0.kind == .initializer }
        let named = initializers.filter { $0.name == name }
        return named.isEmpty ? initializers.filter { !$0.isNamedConstructor } : named
    }
}
