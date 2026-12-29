import Foundation
import Testing
@testable import AcaiCore

@Suite("SourceTreeFingerprint", .timeLimit(.minutes(1)))
struct SourceTreeFingerprintTests {
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SourceTreeFingerprintTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func fingerprint(of directory: URL) -> CodeStateFingerprint {
        SourceTreeFingerprint(directory: directory, excludingDirectories: ["vendored"]).compute()
    }

    private func write(_ contents: String, to path: String, in directory: URL) throws {
        let file = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file, atomically: true, encoding: .utf8)
    }

    @Test("Computing twice over unchanged content gives the same fingerprint")
    func stableAcrossRepeatedComputation() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "hello".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)

        let first = fingerprint(of: dir)
        let second = fingerprint(of: dir)
        #expect(first == second)
    }

    @Test("Editing a file's content changes the fingerprint")
    func detectsAnEditedFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        let before = fingerprint(of: dir)

        // Back-date the original write so a fast test run can't land both writes in the same
        // filesystem-timestamp tick, which would mask the change from a pure mtime comparison.
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-5)], ofItemAtPath: file.path)
        try "goodbye!!!".write(to: file, atomically: true, encoding: .utf8)

        let after = fingerprint(of: dir)
        #expect(before != after)
    }

    @Test("Adding a file changes the fingerprint and the file count")
    func detectsAnAddedFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "hello".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let before = fingerprint(of: dir)

        try "world".write(to: dir.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        let after = fingerprint(of: dir)

        #expect(before != after)
        guard case .fileSystem(_, let count, _) = after else {
            Issue.record("Expected .fileSystem, got \(after)")
            return
        }
        #expect(count == 2)
    }

    @Test("Only the injected directory names are excluded", arguments: [("vendored", true), ("node_modules", false)])
    func excludesOnlyInjectedDirectories(directory: String, isExcluded: Bool) throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write("hello", to: "a.txt", in: dir)
        let before = fingerprint(of: dir)

        try write("library", to: "nested/\(directory)/lib.txt", in: dir)

        #expect((fingerprint(of: dir) == before) == isExcluded)
    }

    @Test("A gitignored file doesn't affect the fingerprint, an included sibling does")
    func followsGitignore() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write("generated/\n", to: ".gitignore", in: dir)
        try write("hello", to: "a.txt", in: dir)
        let before = fingerprint(of: dir)

        try write("output", to: "generated/out.txt", in: dir)
        #expect(fingerprint(of: dir) == before)

        try write("source", to: "written/in.txt", in: dir)
        #expect(fingerprint(of: dir) != before)
    }

    @Test("A change in a symlinked directory is seen, as an analysis follows the link")
    func followsSymlinkedDirectories() throws {
        let dir = try makeTempDirectory()
        let shared = try makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: shared)
        }
        try FileManager.default.createSymbolicLink(
            at: dir.appendingPathComponent("linked"), withDestinationURL: shared)
        let before = fingerprint(of: dir)

        try write("hello", to: "a.txt", in: shared)

        #expect(fingerprint(of: dir) != before)
    }

    @Test("Hidden files don't affect the fingerprint")
    func ignoresHiddenFiles() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write("hello", to: "a.txt", in: dir)
        let before = fingerprint(of: dir)

        try write("state", to: ".state", in: dir)

        #expect(fingerprint(of: dir) == before)
    }

    @Test("A single file (a stored .json baseline) fingerprints as one entry")
    func fingerprintsASingleFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("baseline.json")
        try "{}".write(to: file, atomically: true, encoding: .utf8)

        guard case .fileSystem(_, let count, _) = fingerprint(of: file) else {
            Issue.record("Expected .fileSystem")
            return
        }
        #expect(count == 1)
    }
}
