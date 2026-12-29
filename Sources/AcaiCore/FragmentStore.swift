import Foundation

/// The parsed files the command line, the MCP server and the app share; every read enriches them anew.
public struct FragmentStore: Sendable {
    /// Resolved per access, so a process that sets `ACAI_HOME` after launch still follows it.
    public static var standard: FragmentStore { FragmentStore() }

    public let directory: URL

    let build: ToolBuild

    /// Ceiling on the bytes of fragments no named analysis holds.
    let byteLimit: Int

    /// How long a new fragment stays although nothing refers to it: its analysis may still be running elsewhere.
    let unreferencedLifetime: TimeInterval

    private let activity: FragmentStoreActivity?

    public init(
        directory: URL = AcaiConstants.standard.fragmentStoreDirectory,
        build: ToolBuild = .current,
        byteLimit: Int = AcaiConstants.standard.maximumStoredFragmentBytes,
        unreferencedLifetime: TimeInterval = 3600,
        activity: FragmentStoreActivity? = nil
    ) {
        self.directory = directory
        self.build = build
        self.byteLimit = byteLimit
        self.unreferencedLifetime = unreferencedLifetime
        self.activity = activity
    }

    /// The store next to `analysisStore`'s own directory.
    init(beside analysisStore: AnalysisStore) {
        self.init(directory: analysisStore.directory.deletingLastPathComponent()
            .appendingPathComponent("cache", isDirectory: true))
    }

    // MARK: - Fragments

    var fragmentsDirectory: URL {
        directory.appendingPathComponent("fragments", isDirectory: true)
    }

    func digest(
        ofFragmentFor content: Data, at relativePath: String, language: CodeArtifact.SourceLanguage
    ) -> ContentDigest {
        var digest = ContentDigest(of: build.identifier, language.rawValue, relativePath)
        digest.combine(content)
        return digest
    }

    /// Sharded by the digest's first byte, so no directory grows past a few hundred entries.
    func url(forFragment digest: ContentDigest) -> URL {
        let name = digest.hex
        return fragmentsDirectory
            .appendingPathComponent(String(name.prefix(2)), isDirectory: true)
            .appendingPathComponent("\(name).fragment")
    }

    func holdsFragment(_ digest: ContentDigest) -> Bool {
        FileManager.default.fileExists(atPath: url(forFragment: digest).path)
    }

    func fragment(_ digest: ContentDigest) -> CodeArtifact? {
        guard let data = try? Data(contentsOf: url(forFragment: digest)) else { return nil }
        activity?.recordDecodedFragment()
        return try? FragmentDecoder().decode(CodeArtifact.self, from: data)
    }

    /// Best effort: a failed write only costs the next analysis a parse.
    func write(_ fragment: CodeArtifact, as digest: ContentDigest) {
        activity?.recordEncodedFragment()
        guard let data = try? FragmentEncoder().encode(fragment) else { return }
        try? write(data, to: url(forFragment: digest))
    }

    /// In the order given; `nil` when any of them is gone or unreadable.
    func fragments(_ digests: [ContentDigest]) async -> [CodeArtifact]? {
        let batchSize = max(1, digests.count / (ProcessInfo.processInfo.activeProcessorCount * 4))
        return await withTaskGroup(of: (start: Int, fragments: [CodeArtifact]?).self) { group in
            for start in stride(from: 0, to: digests.count, by: batchSize) {
                let batch = digests[start..<min(start + batchSize, digests.count)]
                group.addTask {
                    (start, await LargeStackRunner.standard.run {
                        let loaded = batch.compactMap(fragment)
                        return loaded.count == batch.count ? loaded : nil
                    })
                }
            }
            var batches: [Int: [CodeArtifact]] = [:]
            for await batch in group {
                guard let fragments = batch.fragments else { return nil }
                batches[batch.start] = fragments
            }
            return batches.sorted { $0.key < $1.key }.flatMap(\.value)
        }
    }

    // MARK: - Files

    func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        activity?.recordWrite(ofBytes: data.count)
    }

    func files(in directory: URL, withExtension pathExtension: String = "json") -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return contents.filter { $0.pathExtension == pathExtension }
    }
}
