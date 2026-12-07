/// A single problem encountered while parsing a source file. The available detail depends on the
/// backend (Tree-sitter gives a location and a generic kind, SwiftSyntax adds a human-readable
/// message).
public struct ParseDiagnostic: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A Tree-sitter `ERROR` node: the parser could not make sense of the input here.
        case error
        /// A token the grammar required but the source omitted (inserted during recovery).
        case missing
        /// A type reference that matched several declared types by simple name and so was left
        /// unresolved (an ambiguous identity — see ``TypeIdentityResolver``) rather than bound to an
        /// arbitrary one. Not a parse failure: the artifact is usable, but an edge may be missing.
        case unresolvedReference
        /// The file itself could not be read (permissions, a vanished file) — parsing never ran.
        case unreadable
        /// The file was deliberately left out of the analysis — it exceeded the per-file size
        /// ceiling (``AcaiConstants/maximumSourceFileBytes``). The message carries its size, so a
        /// type the user expected to find and cannot is explained rather than simply absent.
        case skipped
        /// A pattern in a file the walker consulted — a `.gitignore` line — could not be read as a
        /// rule. Not a parse failure: the analysis ran, but it excluded less (or more) than the
        /// repository asked for.
        case invalidPattern
        /// A build manifest could not be read in full, so source discovery fell back to probing the
        /// filesystem. Not a parse failure: the files that were found parsed fine, but the set of
        /// files may not be the set the build system actually compiles.
        case incompleteDiscovery
        /// The file was not valid UTF-8 and was analysed with each invalid byte replaced by U+FFFD.
        case lossyDecoding

        /// Whether a diagnostic of this kind lowers ``HealthCheck/Report/score``: the source could
        /// not be read as written. A kind that leaves the parse intact is reported but not scored.
        public var lowersTrust: Bool {
            switch self {
            case .error, .missing, .unreadable, .skipped:
                true
            case .unresolvedReference, .invalidPattern, .incompleteDiscovery, .lossyDecoding:
                false
            }
        }

        /// Whether a diagnostic of this kind lowers ``HealthCheck/Report/resolutionScore``: the
        /// source parsed, but a name in it could not be bound to one declared type.
        public var lowersResolution: Bool {
            switch self {
            case .unresolvedReference:
                true
            case .error, .missing, .unreadable, .skipped, .invalidPattern, .incompleteDiscovery,
                 .lossyDecoding:
                false
            }
        }
    }

    public var location: SourceLocation
    public var kind: Kind
    public var message: String

    public init(location: SourceLocation, kind: Kind, message: String) {
        self.location = location
        self.kind = kind
        self.message = message
    }
}
