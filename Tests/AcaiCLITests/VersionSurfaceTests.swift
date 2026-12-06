import Testing
import AcaiCore
@testable import AcaiCLI
@testable import AcaiMCP

@Suite("Version surface parity")
struct VersionSurfaceTests {

    @Test("`acai --version` and the MCP server report the one release version")
    func bothSurfacesReportTheReleaseVersion() {
        #expect(AcaiCommand.configuration.version == AcaiConstants.standard.toolVersion)
        #expect(ServerIdentity().version == AcaiConstants.standard.toolVersion)
    }

    @Test("`--version` prints the release version rather than a usage error")
    func versionFlagPrintsTheVersion() {
        do {
            _ = try AcaiCommand.parseAsRoot(["--version"])
            Issue.record("`--version` should not parse into a command to run")
        } catch {
            #expect(AcaiCommand.exitCode(for: error) == .success)
            #expect(AcaiCommand.message(for: error) == AcaiConstants.standard.toolVersion)
        }
    }
}
