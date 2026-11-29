import Foundation
import Testing

@Suite("mutation_check.sh", .timeLimit(.minutes(10)))
struct MutationCheckTests {

    @Test func everyHunkOutcomeIsClassified() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [repositoryRoot.appendingPathComponent("Scripts/mutation_check_test.sh").path]
        // This runner's loader paths and cores are this package's, not the fixture's it builds.
        var environment = ProcessInfo.processInfo.environment
        for inherited in ["LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"] {
            environment.removeValue(forKey: inherited)
        }
        environment["MUTATION_CHECK_JOBS"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output

        try process.run()
        let log = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()

        #expect(process.terminationStatus == 0, "\(log)")
    }
}
