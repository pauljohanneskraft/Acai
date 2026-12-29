import Foundation

/// Removes what a ``FragmentStore`` no longer needs. A named analysis and its fragments always stay.
struct FragmentEviction {
    private struct StoredFragment {
        let url: URL
        let digest: ContentDigest
        let size: Int
    }

    private struct References: Decodable {
        struct Recipe: Decodable {
            let parts: [Part]
        }

        let recipe: Recipe
    }

    private struct Part: Decodable {
        let fragments: [ContentDigest]
    }

    let store: FragmentStore

    /// Forgets source trees that are gone, then the least recently used ones while over the size limit.
    func run() {
        let forgotten = forgetMissingSources()
        let stored = storedFragments()
        guard forgotten || stored.reduce(0, { $0 + $1.size }) > store.byteLimit else { return }

        let pinned = pinnedFragments()
        let indexes = store.files(in: store.projectsDirectory)
            .compactMap { url in ProjectIndex(contentsOf: url).map { (url: url, fragments: $0.fragments) } }
            .map { (url: $0.url, fragments: $0.fragments, used: $0.url.fileAttributes?.modified ?? .distantPast) }
            .sorted { $0.used < $1.used }
        var users: [ContentDigest: Int] = [:]
        for index in indexes {
            for digest in index.fragments { users[digest, default: 0] += 1 }
        }

        remove(stored.filter { users[$0.digest] == nil && !pinned.contains($0.digest) })
        let evictable = Dictionary(
            stored.filter { users[$0.digest] != nil && !pinned.contains($0.digest) }.map { ($0.digest, $0) },
            uniquingKeysWith: { first, _ in first })
        var bytes = evictable.values.reduce(0) { $0 + $1.size }
        for index in indexes {
            guard bytes > store.byteLimit else { return }
            try? FileManager.default.removeItem(at: index.url)
            for digest in index.fragments {
                users[digest, default: 1] -= 1
                guard users[digest] == 0, let fragment = evictable[digest] else { continue }
                remove([fragment])
                bytes -= fragment.size
            }
        }
    }

    func removeUnreferencedFragments() {
        let referenced = store.files(in: store.projectsDirectory)
            .compactMap { ProjectIndex(contentsOf: $0)?.fragments }
            .reduce(into: pinnedFragments()) { $0.formUnion($1) }
        remove(storedFragments().filter { !referenced.contains($0.digest) })
    }

    /// An index this build can't read is dropped with them: nothing will ever look it up.
    private func forgetMissingSources() -> Bool {
        var forgotten = false
        for url in store.files(in: store.projectsDirectory) {
            if let header = ProjectIndex.Header(contentsOf: url),
               FileManager.default.fileExists(atPath: header.sourcePath) { continue }
            try? FileManager.default.removeItem(at: url)
            forgotten = true
        }
        return forgotten
    }

    /// Reads only the references, so an analysis a newer build stored keeps its fragments too.
    private func pinnedFragments() -> Set<ContentDigest> {
        store.files(in: store.manifestsDirectory).reduce(into: []) { pinned, url in
            guard let data = try? Data(contentsOf: url),
                  let references = try? JSONDecoder().decode(References.self, from: data)
            else { return }
            pinned.formUnion(references.recipe.parts.flatMap(\.fragments))
        }
    }

    private func storedFragments() -> [StoredFragment] {
        let shards = (try? FileManager.default.contentsOfDirectory(
            at: store.fragmentsDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return shards.flatMap(store.files(in:)).compactMap { url in
            guard let digest = ContentDigest(hex: url.deletingPathExtension().lastPathComponent),
                  let size = url.fileAttributes?.size
            else { return nil }
            return StoredFragment(url: url, digest: digest, size: size)
        }
    }

    private func remove(_ fragments: [StoredFragment]) {
        for fragment in fragments {
            try? FileManager.default.removeItem(at: fragment.url)
        }
    }
}
