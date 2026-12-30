import Foundation

/// Computes a ``CodeStateFingerprint/fileSystem(latestModification:fileCount:contentDigest:)`` over
/// a source tree: the newest modification time, a file count, and an order-independent digest
/// folding each file's `(relativePath, mtime, size)` — the digest is what catches a rename/move or
/// content swap alone, which preserve mtime and count. ``directory`` may itself be a single file (a
/// stored `.json` baseline), fingerprinted as one entry.
///
/// Covers the files an analysis may read: `excludedDirectories` and what `.gitignore` leaves out are skipped,
/// except that each of `sourceDirectories` is read whatever it is called.
public struct SourceTreeFingerprint: Sendable {
    public let directory: URL
    public let excludedDirectories: Set<String>

    public let sourceDirectories: [URL]

    public init(directory: URL, excludingDirectories excludedDirectories: Set<String>, sourceDirectories: [URL] = []) {
        self.directory = directory
        self.excludedDirectories = excludedDirectories
        self.sourceDirectories = sourceDirectories
    }

    public func compute() -> CodeStateFingerprint {
        compute(reading: DirectoryReadCache())
    }

    func compute(reading reads: DirectoryReadCache) -> CodeStateFingerprint {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
        if let file = FileFingerprint(of: directory, relativePath: directory.lastPathComponent, keys: keys) {
            return .fileSystem(latestModification: file.modified, fileCount: 1, contentDigest: file.stableHash)
        }

        var tree = TreeListing(root: directory, excludedDirectories: excludedDirectories, reads: reads)
        tree.add(directory)
        let gitignore = GitignoreFilter(root: directory, readingRulesIn: tree.ignoringDirectories)
        for source in sourceDirectories.sorted(by: { $0.path < $1.path }) { tree.add(source) }

        var latest = Date.distantPast
        var count = 0
        var digest: UInt64 = 0
        for (relativePath, location) in tree.files where gitignore.includes(relativePath) {
            guard let file = FileFingerprint(of: location, relativePath: relativePath, keys: keys)
            else { continue }
            count += 1
            latest = max(latest, file.modified)
            digest &+= file.stableHash
        }
        return .fileSystem(latestModification: latest, fileCount: count, contentDigest: digest)
    }
}

private struct TreeListing {
    let root: URL
    let excludedDirectories: Set<String>
    let reads: DirectoryReadCache

    private(set) var files: [String: URL] = [:]
    private(set) var ignoringDirectories: [URL] = []
    private var listedDirectories: Set<String> = []

    init(root: URL, excludedDirectories: Set<String>, reads: DirectoryReadCache) {
        self.root = root
        self.excludedDirectories = excludedDirectories
        self.reads = reads
    }

    /// `source` may be a single file, as a manifest can name one.
    mutating func add(_ source: URL) {
        let sourcePath = source.relativePath(from: root)
        guard !listedDirectories.contains(sourcePath), files[sourcePath] == nil else { return }
        if (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == false {
            files[sourcePath] = source.resolvingSymlinksInPath()
            return
        }
        var walk = DirectoryTreeWalk(excludedDirectories: excludedDirectories)
        walk.reads = reads
        walk.walkListed(from: source) { parent, entries in
            let parentPath = parent.relativePath(from: root)
            listedDirectories.insert(parentPath)
            for entry in entries {
                if entry.name == GitignoreFilter.fileName { ignoringDirectories.append(parent) }
                guard !entry.name.hasPrefix(".") else { continue }
                files[parentPath.isEmpty ? entry.name : "\(parentPath)/\(entry.name)"] = entry.resolved
            }
        }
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
