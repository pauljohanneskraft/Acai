import AcaiCore

extension TypeDeclaration {

    /// The initializers a construction spelling `name` can target. The kind selects the set, since
    /// each language names its constructor differently; the name then separates the forms Dart and
    /// C++ distinguish, so a bare `Thing()` does not reach `Thing.named`.
    func initializers(named name: String) -> [Member] {
        let initializers = members.filter { $0.kind == .initializer }
        let named = initializers.filter { $0.name == name }
        return named.isEmpty ? initializers : named
    }
}
