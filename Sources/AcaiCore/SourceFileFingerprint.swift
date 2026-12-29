import Foundation

/// A file's modification date and size, read without opening it.
struct SourceFileFingerprint {
    /// Covers filesystems with second-granular timestamps, where a same-size rewrite within the same
    /// second as the last one leaves `(modified, size)` unchanged.
    static let settlingInterval: TimeInterval = 2

    let modified: Date
    let size: Int
    /// Whether `(modified, size)` can be trusted to identify the content.
    let isSettled: Bool

    /// The symlink is resolved first so a link is fingerprinted by what it points at.
    init?(file: URL, now: Date = Date()) {
        let resolvedPath = file.resolvingSymlinksInPath().path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolvedPath),
              let modified = attributes[.modificationDate] as? Date,
              let size = (attributes[.size] as? NSNumber)?.intValue
        else { return nil }
        self.modified = modified
        self.size = size
        self.isSettled = modified < now.addingTimeInterval(-Self.settlingInterval)
    }
}
