import Foundation

extension StoredAnalysis {
    public enum Lookup: Equatable, Sendable {
        case found(StoredAnalysis)
        case absent
        /// Only analyses restricted to some languages or files are stored.
        case partial
        /// Written in a format this build does not read; the schema version is given when it says one.
        case unreadable(schemaVersion: Int?)
    }

    fileprivate struct Version: Decodable {
        let schemaVersion: Int
    }
}

extension FragmentStore {
    var manifestsDirectory: URL {
        directory.appendingPathComponent("manifests", isDirectory: true)
    }

    /// Throws for a name that would leave the manifest directory or be hidden in it.
    public func url(forName name: String) throws -> URL {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\0") else {
            throw ValidationError(
                "'\(name)' can't name a stored analysis. Use a name without '/' that doesn't start with '.'.")
        }
        return manifestsDirectory.appendingPathComponent("\(name).json")
    }

    public var storedNames: [String] {
        files(in: manifestsDirectory).map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    public func lookup(named name: String) -> StoredAnalysis.Lookup {
        guard let url = try? url(forName: name), let data = try? Data(contentsOf: url) else { return .absent }
        let decoder = JSONDecoder()
        guard let analysis = try? decoder.decode(StoredAnalysis.self, from: data),
              analysis.formatVersion == StoredAnalysis.currentFormatVersion,
              analysis.schemaVersion <= CodeArtifact.currentSchemaVersion
        else {
            let version = try? decoder.decode(StoredAnalysis.Version.self, from: data)
            return .unreadable(schemaVersion: version?.schemaVersion)
        }
        return .found(analysis)
    }

    /// Refuses an analysis whose fragments did not all reach the disk, leaving an earlier one of that name as it was.
    func write(_ analysis: StoredAnalysis, named name: String) throws {
        let url = try url(forName: name)
        guard lookup(named: name) != .found(analysis) else { return }
        guard analysis.recipe.fragments.allSatisfy(holdsFragment) else {
            throw ValidationError(
                "The analysis could not be written to \(directory.path). "
                + "Check that the folder is writable and the disk has free space.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try write(encoder.encode(analysis), to: url)
    }
}
