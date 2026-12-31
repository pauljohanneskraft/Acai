import AcaiCore
import Foundation

/// Everything the snapshot cache reads from disk to decide whether a snapshot is current.
protocol SnapshotFileSystem: Sendable {
    func resolvedURL(for path: String) -> URL
    /// `nil` when nothing exists at `url`.
    func isDirectory(at url: URL) -> Bool?
    func fingerprint(of url: URL) -> CodeStateFingerprint
    /// `nil` where changes can't be observed, so the tree has to be read to notice one.
    func watchTree(at url: URL) -> (any TreeWatch)?
}

/// Observes a directory tree from its creation on.
protocol TreeWatch: Sendable {
    /// Stays `true` once anything in the tree has changed.
    var hasChanged: Bool { get }
}

struct LocalSnapshotFileSystem: SnapshotFileSystem {
    func resolvedURL(for path: String) -> URL {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
    }

    func isDirectory(at url: URL) -> Bool? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
        return isDirectory.boolValue
    }

    func fingerprint(of url: URL) -> CodeStateFingerprint {
        SourceTreeFingerprint(directory: url).compute()
    }

    func watchTree(at url: URL) -> (any TreeWatch)? {
        #if os(macOS)
        FileEventTreeWatch(directory: url)
        #else
        nil
        #endif
    }
}
