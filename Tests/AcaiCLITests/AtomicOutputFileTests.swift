import Foundation
import Testing
@testable import AcaiCLI

@Suite("Atomic output file")
struct AtomicOutputFileTests {

    private struct Interrupted: Error {}

    @Test func replacesTheFileWithEveryChunk() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try Data("a much longer earlier report".utf8).write(to: file)
            try AtomicOutputFile(path: file.path).write { sink in
                try sink.write(Data("[1,".utf8))
                try sink.write("2]")
            }
            #expect(try Data(contentsOf: file) == Data("[1,2]".utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["report.json"])
        }
    }

    @Test(arguments: [0o600, 0o640, 0o755])
    func keepsThePermissionsOfTheEarlierFile(permissions: Int) async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try Data("earlier".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
            try AtomicOutputFile(path: file.path).write { try $0.write("text") }
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == permissions)
            #expect(try Data(contentsOf: file) == Data("text".utf8))
        }
    }

    @Test func aNewFileIsReadableAndWritableByItsOwner() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try AtomicOutputFile(path: file.path).write { try $0.write("text") }
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let permissions = try #require(attributes[.posixPermissions] as? NSNumber).intValue
            #expect(permissions & 0o600 == 0o600)
        }
    }

    @Test func aFailedWriteLeavesTheEarlierFileAlone() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try Data("earlier".utf8).write(to: file)
            #expect(throws: Interrupted.self) {
                try AtomicOutputFile(path: file.path).write { sink in
                    try sink.write("partial")
                    throw Interrupted()
                }
            }
            #expect(try Data(contentsOf: file) == Data("earlier".utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["report.json"])
        }
    }

    @Test func anUnwritablePathIsNamed() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let missing = directory.appendingPathComponent("missing/report.json").path
            let error = #expect(throws: OutputFileError.self) {
                try AtomicOutputFile(path: missing).write { try $0.write("text") }
            }
            #expect(error?.errorDescription == "Could not write to \(missing): No such file or directory.")

            #expect(throws: OutputFileError.self) {
                try AtomicOutputFile(path: directory.path).write { try $0.write("text") }
            }
        }
    }
}
