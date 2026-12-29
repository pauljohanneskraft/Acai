import Foundation
@testable import AcaiCore

/// A source tree plus its own private fragment store, so one test's fragments can never be another's.
struct FragmentStoreFixture {
    let directory: URL
    let root: URL
    let parser = FragmentCountingParser()

    var storeDirectory: URL { directory.appendingPathComponent("store", isDirectory: true) }

    /// `.gx` files are a second language beside the `.fx` ones.
    var service: AnalysisService {
        AnalysisService(parsers: [parser, FragmentCountingParser(language: "second", fileExtension: "gx")])
    }

    var sourcePath: String { root.standardizedFileURL.resolvingSymlinksInPath().path }

    init(modifiedSecondsAgo age: TimeInterval = 3600) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AcaiCoreFragmentStore-\(UUID().uuidString)", isDirectory: true)
        root = directory.appendingPathComponent("source", isDirectory: true)
        for name in ["A", "B", "C"] {
            try write("content-\(name)", to: "\(name).fx", modifiedSecondsAgo: age)
        }
    }

    func store(
        build: String = "test", byteLimit: Int = .max, unreferencedLifetime: TimeInterval = 0,
        activity: FragmentStoreActivity? = nil
    ) -> FragmentStore {
        FragmentStore(
            directory: storeDirectory, build: ToolBuild(identifier: build), byteLimit: byteLimit,
            unreferencedLifetime: unreferencedLifetime, activity: activity)
    }

    func cache(
        for source: URL? = nil, build: String = "test", byteLimit: Int = .max, activity: FragmentStoreActivity? = nil
    ) -> AnalysisCache {
        AnalysisCache(store: store(build: build, byteLimit: byteLimit, activity: activity), for: source ?? root)
    }

    var fragmentFiles: [URL] { fragmentFiles(in: store()) }

    func fragmentFiles(in store: FragmentStore) -> [URL] {
        let files = FileManager.default.enumerator(at: store.fragmentsDirectory, includingPropertiesForKeys: nil)
        return (files?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "fragment" }
    }

    var fragmentBytes: Int {
        fragmentFiles.reduce(0) { $0 + ($1.fileAttributes?.size ?? 0) }
    }

    func makeSourceTree(named name: String, files: [String: String]) throws -> URL {
        let tree = directory.appendingPathComponent(name, isDirectory: true)
        for (path, content) in files {
            try write(content, to: path, in: tree, modified: Date().addingTimeInterval(-3600))
        }
        return tree
    }

    func write(_ content: String, to path: String, modifiedSecondsAgo age: TimeInterval) throws {
        try write(content, to: path, modified: Date().addingTimeInterval(-age))
    }

    func write(_ content: String, to path: String, in tree: URL? = nil, modified: Date) throws {
        let url = (tree ?? root).appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}
