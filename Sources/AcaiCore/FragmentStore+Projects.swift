import Foundation

extension FragmentStore {
    var projectsDirectory: URL {
        directory.appendingPathComponent("projects", isDirectory: true)
    }

    func projectIndex(forSourceAt path: String) -> ProjectIndex? {
        guard let index = ProjectIndex(contentsOf: url(forSourceAt: path)), index.sourcePath == path
        else { return nil }
        return index
    }

    func write(_ index: ProjectIndex) throws {
        try write(index.encoded(), to: url(forSourceAt: index.sourcePath))
    }

    /// Eviction drops the least recently used index first, and an unchanged analysis writes none.
    func markUsed(sourcePath: String) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: url(forSourceAt: sourcePath).path)
    }

    /// Whichever build used it last wins, so an analysis the app or an MCP session made is found too.
    public func lookup(sourcePath: String) -> StoredAnalysis.Lookup {
        let prefix = namePrefix(forSourceAt: sourcePath)
        let indexes = files(in: projectsDirectory)
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { ($0.fileAttributes?.modified ?? .distantPast) > ($1.fileAttributes?.modified ?? .distantPast) }
            .compactMap(ProjectIndex.init(contentsOf:))
            .filter { $0.sourcePath == sourcePath }
        if let analysis = indexes.lazy.compactMap(\.completeAnalysis).first { return .found(analysis) }
        return indexes.isEmpty ? .absent : .partial
    }

    /// Empties the source tree's indexes, which the next ``FragmentEviction`` takes as gone. Returns at once;
    /// the fragments no other source tree or named analysis holds go in the background.
    func removeProject(sourcePath: String) throws {
        let prefix = namePrefix(forSourceAt: sourcePath)
        let indexes = files(in: projectsDirectory).filter { $0.lastPathComponent.hasPrefix(prefix) }
        guard !indexes.isEmpty else { return }
        for index in indexes {
            try Data().write(to: index, options: .atomic)
        }
        DispatchQueue.global(qos: .utility).async { FragmentEviction(store: self).run() }
    }

    private func url(forSourceAt path: String) -> URL {
        projectsDirectory.appendingPathComponent(
            "\(namePrefix(forSourceAt: path))\(ContentDigest(of: build.identifier).hex).json")
    }

    private func namePrefix(forSourceAt path: String) -> String {
        "\(ContentDigest(of: path).hex)-"
    }
}

extension URL {
    struct FileAttributes {
        let modified: Date
        let size: Int
    }

    var fileAttributes: FileAttributes? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let modified = attributes[.modificationDate] as? Date,
              let size = (attributes[.size] as? NSNumber)?.intValue
        else { return nil }
        return FileAttributes(modified: modified, size: size)
    }
}
