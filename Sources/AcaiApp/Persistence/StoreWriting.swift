import AcaiCore
import Foundation

/// Every file a `ProjectStore` saves, behind one seam so a test can count them.
protocol StoreWriting: Sendable {
    func write(_ value: some Encodable, to url: URL) throws
    func write(
        _ artifact: CodeArtifact, sourcePath: String, fingerprint: CodeStateFingerprint, in store: AnalysisStore
    ) throws
}

struct DiskStoreWriter: StoreWriting {
    func write(_ value: some Encodable, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    func write(
        _ artifact: CodeArtifact, sourcePath: String, fingerprint: CodeStateFingerprint, in store: AnalysisStore
    ) throws {
        try store.write(artifact, sourcePath: sourcePath, fingerprint: fingerprint)
    }
}
