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
            let large = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
            try AtomicOutputFile(path: file.path).write { sink in
                try sink.write(large)
                try sink.write("end")
            }
            #expect(try Data(contentsOf: file) == large + Data("end".utf8))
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

    @Test func aNewFileHasTheUsualPermissions() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try AtomicOutputFile(path: file.path).write { try $0.write("text") }
            let usual = directory.appendingPathComponent("usual")
            fclose(try #require(fopen(usual.path, "w")))
            let permissions = try [file, usual].map {
                try FileManager.default.attributesOfItem(atPath: $0.path)[.posixPermissions] as? NSNumber
            }
            #expect(permissions[0] != nil && permissions[0] == permissions[1])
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

    @Test func noPartialFileIsVisibleWhileWriting() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            try AtomicOutputFile(path: directory.appendingPathComponent("report.json").path).write { sink in
                try sink.write("partial")
                #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
            }
        }
    }

    @Test func aFailedWriteNamesTheOutput() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let file = directory.appendingPathComponent("report.json")
            try Data().write(to: file)
            let readOnly = try FileHandle(forReadingFrom: file)
            defer { try? readOnly.close() }
            let error = #expect(throws: OutputFileError.self) {
                try FileHandleSink(handle: readOnly, name: "report.json").write("text")
            }
            #expect(error?.errorDescription == "Could not write to report.json: Bad file descriptor.")
        }
    }

    @Test func anUnwritablePathIsNamed() async throws {
        try await CLITestSupport.withTempDirectory { directory in
            let missing = directory.appendingPathComponent("missing/report.json").path
            let error = #expect(throws: OutputFileError.self) {
                try AtomicOutputFile(path: missing).write { try $0.write("text") }
            }
            #expect(error?.errorDescription == "Could not write to \(missing): No such file or directory.")

            let folder = directory.appendingPathComponent("folder")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            #expect(throws: OutputFileError.self) {
                try AtomicOutputFile(path: folder.path).write { try $0.write("text") }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["folder"])
        }
    }
}
