/// Collects one diagnostic per ambiguous name per file, skipping any an earlier pass already recorded.
struct AmbiguityReporter {
    private struct Finding: Hashable {
        let message: String
        let filePath: String
    }

    private struct Reference: Hashable {
        let typeID: String
        let name: String
    }

    private var seen: Set<Finding>
    private var referencedByEdge: Set<Reference> = []
    private(set) var diagnostics: [ParseDiagnostic] = []

    init(recorded: [ParseDiagnostic]) {
        seen = Set(recorded.filter { $0.kind == .unresolvedReference }.map {
            Finding(message: $0.message, filePath: $0.location.filePath)
        })
    }

    mutating func recordEdge(_ name: String, from typeID: String, at location: SourceLocation?) {
        referencedByEdge.insert(Reference(typeID: typeID, name: name))
        record(name, at: location)
    }

    /// Skipped when an edge already names it: that edge knows the declaring file, which may be an extension's.
    mutating func recordSupertype(_ name: String, of type: TypeDeclaration) {
        guard !referencedByEdge.contains(Reference(typeID: type.id, name: name)) else { return }
        record(name, at: type.location)
    }

    private mutating func record(_ name: String, at location: SourceLocation?) {
        guard let location, !location.filePath.isEmpty else { return }
        let diagnostic = ParseDiagnostic(
            location: location,
            kind: .unresolvedReference,
            message: "Ambiguous type reference '\(name)': several declared types share this simple name, "
                + "so references to it from this file were left unresolved. Qualify the name to disambiguate.")
        guard seen.insert(Finding(message: diagnostic.message, filePath: location.filePath)).inserted else { return }
        diagnostics.append(diagnostic)
    }
}
