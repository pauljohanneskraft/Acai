/// Collects one ambiguous-name diagnostic per (name, file): a name several declared types share is
/// a property of the name, not of each edge that mentions it.
struct AmbiguityReporter {
    private struct Key: Hashable {
        let name: String
        let filePath: String
    }

    private var seen: Set<Key> = []
    private(set) var diagnostics: [ParseDiagnostic] = []

    /// Drops a reference it cannot place in a file: a pathless diagnostic is not a jump target.
    /// The message names only `name`, so a second pass reproduces it exactly and is filtered.
    mutating func record(_ name: String, at location: SourceLocation?) {
        guard let location, !location.filePath.isEmpty else { return }
        guard seen.insert(Key(name: name, filePath: location.filePath)).inserted else { return }
        diagnostics.append(ParseDiagnostic(
            location: location,
            kind: .unresolvedReference,
            message: "Ambiguous type reference '\(name)': several declared types share this simple name, "
                + "so references to it from this file were left unresolved. Qualify the name to disambiguate."))
    }
}
