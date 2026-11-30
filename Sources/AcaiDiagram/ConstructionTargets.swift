import AcaiCore

extension TypeDeclaration {

    /// The initializers a construction spelling `name` can target.
    ///
    /// Each language names its constructor differently — `init`, the type itself, `constructor`,
    /// `__init__` — so the kind is what selects the set. The name then separates only the forms a
    /// language really does distinguish: Dart and C++ name the unnamed constructor after the type and
    /// give every other one its own name, so a bare `Thing()` must not reach `Thing.named`.
    func initializers(named name: String) -> [Member] {
        let initializers = members.filter { $0.kind == .initializer }
        let named = initializers.filter { $0.name == name }
        return named.isEmpty ? initializers : named
    }
}
