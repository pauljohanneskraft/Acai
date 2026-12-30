import Foundation

/// Computes a ``CodeStateFingerprint/fileSystem(latestModification:fileCount:contentDigest:)`` over
/// a source tree: the newest modification time, a file count, and an order-independent digest
/// folding each file's `(relativePath, mtime, size)` — the digest is what catches a rename/move or
/// content swap alone, which preserve mtime and count. ``directory`` may itself be a single file (a
/// stored `.json` baseline), fingerprinted as one entry.
///
/// Covers the files an analysis may read: `excludedDirectories` and what `.gitignore` leaves out are skipped.
public struct SourceTreeFingerprint: Sendable {
    public let directory: URL
    public let excludedDirectories: Set<String>

    public init(directory: URL, excludingDirectories excludedDirectories: Set<String>) {
        self.directory = directory
        self.excludedDirectories = excludedDirectories
    }

    public func compute() -> CodeStateFingerprint {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        if let file = FileFingerprint(of: directory, relativePath: directory.lastPathComponent, keys: keys) {
            return .fileSystem(latestModification: file.modified, fileCount: 1, contentDigest: file.stableHash)
        }

        var candidates: [(relativePath: String, location: URL)] = []
        var ignoringDirectories: [URL] = []
        DirectoryTreeWalk(excludedDirectories: excludedDirectories).walkListed(from: directory) { parent, files in
            let parentPath = parent.relativePath(from: directory)
            for file in files {
                if file.name == GitignoreFilter.fileName { ignoringDirectories.append(parent) }
                guard !file.name.hasPrefix(".") else { continue }
                candidates.append((parentPath.isEmpty ? file.name : "\(parentPath)/\(file.name)", file.resolved))
            }
        }
        let gitignore = GitignoreFilter(root: directory, readingRulesIn: ignoringDirectories)

        var latest = Date.distantPast
        var count = 0
        var digest: UInt64 = 0
        for candidate in candidates where gitignore.includes(candidate.relativePath) {
            guard let file = FileFingerprint(of: candidate.location, relativePath: candidate.relativePath, keys: keys)
            else { continue }
            count += 1
            latest = max(latest, file.modified)
            digest &+= file.stableHash
        }
        return .fileSystem(latestModification: latest, fileCount: count, contentDigest: digest)
    }
}

private struct FileFingerprint {
    let relativePath: String
    let modified: Date
    let size: Int

    /// `nil` for anything but a regular file.
    init?(of url: URL, relativePath: String, keys: Set<URLResourceKey>) {
        guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
        self.relativePath = relativePath
        self.modified = values.contentModificationDate ?? .distantPast
        self.size = values.fileSize ?? 0
    }

    /// FNV-1a hash, seed-free so it's deterministic across the process's lifetime.
    var stableHash: UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(relativePath)|\(modified.timeIntervalSinceReferenceDate.bitPattern)|\(size)".utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}
