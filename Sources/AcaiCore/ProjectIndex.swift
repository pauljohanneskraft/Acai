import Foundation

/// Which fragments one source tree's files parsed to, so an unchanged file is found from a stat alone.
struct ProjectIndex: Equatable, Sendable {
    static let currentFormatVersion = 1

    /// Read on its own to learn where an index belongs without decoding all of it.
    struct Header: Codable, Equatable, Sendable {
        var formatVersion = ProjectIndex.currentFormatVersion
        let sourcePath: String
    }

    struct File: Codable, Equatable, Sendable {
        let modified: Date
        let size: Int
        let fragment: ContentDigest
        let isSettled: Bool

        init(_ fingerprint: SourceFileFingerprint, fragment: ContentDigest) {
            self.modified = fingerprint.modified
            self.size = fingerprint.size
            self.fragment = fragment
            self.isSettled = fingerprint.isSettled
        }

        func matches(_ fingerprint: SourceFileFingerprint) -> Bool {
            isSettled && modified == fingerprint.modified && size == fingerprint.size
        }

        /// Leaves out `isSettled`: a file that has merely aged is unchanged, so it must not cause a write.
        static func == (lhs: File, rhs: File) -> Bool {
            lhs.modified == rhs.modified && lhs.size == rhs.size && lhs.fragment == rhs.fragment
        }
    }

    private struct Body: Codable {
        let files: [String: [String: File]]
        let completeAnalysis: StoredAnalysis?
    }

    private let header: Header

    /// By the parsing language's raw value, then by path relative to the source tree.
    var files: [String: [String: File]] = [:]

    /// The latest analysis that covered the whole tree, with no language or file filter.
    var completeAnalysis: StoredAnalysis?

    init(sourcePath: String) {
        self.header = Header(sourcePath: sourcePath)
    }

    var sourcePath: String { header.sourcePath }

    var fragments: Set<ContentDigest> {
        Set(files.values.flatMap { $0.values.map(\.fragment) })
            .union(completeAnalysis?.recipe.fragments ?? [])
    }

    /// Files a partial analysis did not look at keep their records.
    mutating func merge(_ analyzed: [String: [String: File]]) {
        files.merge(analyzed) { known, new in known.merging(new) { _, new in new } }
    }
}

// MARK: - On disk

extension ProjectIndex {
    init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url),
              let end = data.firstIndex(of: UInt8(ascii: "\n")),
              let header = Header(line: data[..<end]),
              let body = try? JSONDecoder().decode(Body.self, from: data[data.index(after: end)...])
        else { return nil }
        self.header = header
        self.files = body.files
        self.completeAnalysis = body.completeAnalysis
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        return try encoder.encode(header) + Data("\n".utf8)
            + encoder.encode(Body(files: files, completeAnalysis: completeAnalysis))
    }
}

extension ProjectIndex.Header {
    init?(contentsOf url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: 64 * 1024),
              let end = start.firstIndex(of: UInt8(ascii: "\n"))
        else { return nil }
        self.init(line: start[..<end])
    }

    fileprivate init?(line: Data) {
        guard let header = try? JSONDecoder().decode(Self.self, from: line),
              header.formatVersion == ProjectIndex.currentFormatVersion
        else { return nil }
        self = header
    }
}
