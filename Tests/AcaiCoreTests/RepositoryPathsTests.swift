import Foundation
import Testing
import AcaiTestSupport

@Suite("Repository paths")
struct RepositoryPathsTests {
    @Test(arguments: ["Tests", "Tests/Target", "Tests/Target/Deeper/Still"])
    func theRootIsTheDirectoryOfTheManifestHoweverDeepTheFileIs(directoryPath: String) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RepositoryPaths-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent(directoryPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("Package.swift"))

        let paths = RepositoryPaths(filePath: directory.appendingPathComponent("A.swift").path)

        #expect(paths.root.path == root.path)
        #expect(paths.examples.path == root.path + "/Examples")
        #expect(paths.testTarget("Target").path == root.path + "/Tests/Target")
        #expect(paths.fixtures(for: "Target").path == root.path + "/Tests/Target/Fixtures")
    }

    @Test func withoutAnArgumentItStartsFromTheCallingFile() {
        let thisTarget = RepositoryPaths().testTarget("AcaiCoreTests").path

        #expect(#filePath.hasPrefix(thisTarget + "/"))
    }
}
