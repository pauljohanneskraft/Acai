import Foundation
import Testing
import AcaiTestSupport

@Suite("Repository paths")
struct RepositoryPathsTests {
    @Test(arguments: ["Tests/A.swift", "Tests/Target/A.swift", "Tests/Target/Deeper/Still/A.swift"])
    func theRootIsTheDirectoryOfTheManifestHoweverDeepTheFileIs(relativePath: String) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RepositoryPaths-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("Package.swift"))

        let paths = RepositoryPaths(filePath: file.path)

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
