import Foundation
import Testing

// Opt-in: its nested SwiftPM builds hold the machine for ~100s, which trips the time limit of every
// other test sharing a `swift test --parallel` run.
@Suite(
    "mutation_check.sh",
    .enabled(if: ProcessInfo.processInfo.environment["ACAI_RUN_SCRIPT_TESTS"] != nil),
    .timeLimit(.minutes(10))
)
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
