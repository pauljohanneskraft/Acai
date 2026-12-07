/// Collects the ambiguous-name diagnostics one enrichment pass produces, one per (name, file).
/// A name shared by several declared types is a property of the name, not of each edge that
/// mentions it, so reporting it per edge buried the parse-trust signal under hundreds of repeats
/// of the same finding.
struct AmbiguityReporter {
    private struct Key: Hashable {
        let name: String
        let filePath: String
    }

    private var seen: Set<Key> = []
    private(set) var diagnostics: [ParseDiagnostic] = []

    /// Drops a reference it cannot place in a file: a diagnostic with no path is not a jump target.
    /// The message names only `name`, so re-running enrichment reproduces it exactly and the
    /// caller's duplicate filter recognises it.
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
