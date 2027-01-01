/// What an analysis would read of a source tree, without reading the files' contents.
public struct SourceTreeState: Sendable {
    public let fingerprint: CodeStateFingerprint
    /// Whether a change outside the directory can change the fingerprint, as a linked file's target can.
    public let readsOutsideDirectory: Bool

    public init(fingerprint: CodeStateFingerprint, readsOutsideDirectory: Bool) {
        self.fingerprint = fingerprint
        self.readsOutsideDirectory = readsOutsideDirectory
    }
}
