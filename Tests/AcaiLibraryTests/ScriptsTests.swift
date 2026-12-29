import Foundation
import Testing

struct ScriptsTests {
    private static let scripts = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts", isDirectory: true)

    private static let scriptNames = (try? FileManager.default.contentsOfDirectory(atPath: scripts.path))?
        .filter { $0.hasSuffix(".sh") }.sorted() ?? []

    @Test("Paths a journey can't reach skip the journeys", arguments: [
        "Sources/AcaiJS/A.swift", "Sources/AcaiJVM/A.swift", "Sources/AcaiDart/A.swift",
        "Sources/AcaiPython/A.swift", "Sources/CPythonScanner/scanner.c", "Sources/AcaiCFamily/A.swift",
        "Sources/AcaiCLI/A.swift", "Sources/AcaiMCP/A.swift",
        "Tests/AcaiCoreTests/A.swift", "Examples/README.md", "Formula/acai.rb", "Guides.docc/Guides.md",
        ".claude/settings.json", ".claude-plugin/marketplace.json", ".github/images/app.png",
        "Sources/AcaiApp/AcaiApp.docc/AcaiApp.md",
        "README.md", "CLAUDE.md", "LICENSE", "action.yml", ".codecov.yml", ".swiftlint.yml", "quality.yml",
        ".github/copilot-instructions.md", ".github/workflows/docs.yml", ".github/workflows/release.yml",
        "Scripts/app_create.sh", "Scripts/cli_install.sh", "Scripts/mcp_launch.sh", "Scripts/audit.sh",
        "Scripts/ci_import_development_certificate.sh",
        "Scripts/ci_render_memory_budget.sh", "Scripts/docs_generate.sh", "Scripts/generate_licenses.sh",
        "Scripts/snapshots_accept.sh", "Scripts/verify.sh"
    ])
    func journeyIndependentPath(path: String) throws {
        #expect(try needsJourneys(changedPaths: [path]) == "false")
    }

    @Test("Paths that only resemble a listed one run the journeys", arguments: [
        "Sources/AcaiJSON/A.swift", "Sources/AcaiJVMs/A.swift", "Sources/AcaiDarts/A.swift",
        "Sources/AcaiPythons/A.swift", "Sources/CPythonScanners/scanner.c", "Sources/AcaiCFamilyTree/A.swift",
        "Sources/AcaiCLIs/A.swift", "Sources/AcaiMCPs/A.swift", "App/Sources/AcaiJS/A.swift",
        "Sources/NotAcaiJS/A.swift", "Sources/NotAcaiJVM/A.swift", "Sources/NotAcaiDart/A.swift",
        "Sources/NotAcaiPython/A.swift", "Sources/NotCPythonScanner/scanner.c", "Sources/NotAcaiCFamily/A.swift",
        "Sources/NotAcaiCLI/A.swift", "Sources/NotAcaiMCP/A.swift",
        "App/Tests/A.swift", "App/Examples/A.swift", "App/Formula/acai.rb", "Guides-docc/Guides.md",
        "Tests.swift", "Examples.md", "Formula.rb",
        "App/.claude/settings.json", "App/.claude-plugin/marketplace.json", "App/.github/images/app.png",
        "xclaude/settings.json", "xclaude-plugin/marketplace.json", "xgithub/images/app.png",
        ".claude.json", ".claude-plugin.json", ".github/images.png",
        "Sources/AcaiApp/AcaiApp-docc/AcaiApp.md", "Sources/AcaiApp/AcaiApp.doccarchive/AcaiApp.md",
        "App/README.md", "README.md.swift", "README-md", "App/CLAUDE.md", "CLAUDE.md.swift", "CLAUDE-md",
        "App/LICENSE", "LICENSES", "App/action.yml", "action.yml.swift", "action-yml",
        "App/.codecov.yml", ".codecov.yml.swift", "xcodecov.yml", ".codecov-yml",
        "App/.swiftlint.yml", ".swiftlint.yml.swift", "xswiftlint.yml", ".swiftlint-yml",
        "App/AcaiUITests/Fixtures/seeded/quality.yml", "quality.yml.swift", "quality-yml",
        "App/.github/copilot-instructions.md", ".github/copilot-instructions.md.swift",
        "xgithub/copilot-instructions.md", ".github/copilot-instructions-md",
        ".github/workflows/build-test.yml", ".github/workflows/xdocs.yml", ".github/workflows/xrelease.yml",
        ".github/workflows/docs.yml.swift", ".github/workflows/docs-yml",
        ".github/workflows/release.yml.swift", "App/.github/workflows/docs.yml", "xgithub/workflows/docs.yml",
        "App/Scripts/app_create.sh", "Scripts/app_create.sh.swift", "Scripts/app_create-sh", "Scripts/app.sh",
        "Scripts/xapp_create.sh", "Scripts/xcli_install.sh", "Scripts/xmcp_launch.sh", "Scripts/audits.sh",
        "Scripts/xaudit.sh", "Scripts/xci_render_memory_budget.sh", "Scripts/xdocs_generate.sh",
        "Scripts/xgenerate_licenses.sh", "Scripts/xsnapshots_accept.sh", "Scripts/xverify.sh",
        "Scripts/xci_import_development_certificate.sh", "Scripts/ci_import_development_certificates.sh",
        "Scripts/ci_render_memory_budgets.sh", "Scripts/docs_generated.sh", "Scripts/generate_license.sh",
        "App/Scripts/verify.sh", "Scripts/snapshots_accepted.sh", "Scripts/verify.sh.swift", "Scripts/verify-sh",
        "Scripts/ci_needs_journeys.sh", "Scripts/simulator_prepare.sh", "Scripts/snapshot_drift_summary.sh",
        "Scripts/sync_ui_snapshots.sh", "Scripts/ui_test_shard.sh",
        "Sources/AcaiApp/A.swift", "Package.swift"
    ])
    func journeyRelevantPath(path: String) throws {
        #expect(try needsJourneys(changedPaths: [path]) == "true")
    }

    @Test("One journey-relevant path is enough, and an empty diff runs the journeys")
    func severalPaths() throws {
        #expect(try needsJourneys(changedPaths: ["README.md", "Tests/A.swift"]) == "false")
        #expect(try needsJourneys(changedPaths: ["README.md", "Sources/AcaiApp/A.swift", "Tests/A.swift"]) == "true")
        #expect(try needsJourneys(changedPaths: []) == "true")
    }

    @Test("Every script runs in bash's strict mode", arguments: scriptNames)
    func strictMode(script: String) throws {
        let lines = try contents(of: script).components(separatedBy: "\n")
        #expect(lines.first == "#!/usr/bin/env bash")
        #expect(lines.first { !$0.isEmpty && !$0.hasPrefix("#") } == "set -euo pipefail")
    }

    @Test("Scripts name only scripts that exist", arguments: scriptNames)
    func namedScriptsExist(script: String) throws {
        let named = try contents(of: script).matches(of: /[A-Za-z0-9_-]+\.sh\b/).map { String($0.output) }
        #expect(Set(named).subtracting(Self.scriptNames).isEmpty)
    }

    private func contents(of script: String) throws -> String {
        try String(contentsOf: Self.scripts.appendingPathComponent(script), encoding: .utf8)
    }

    private func needsJourneys(changedPaths: [String]) throws -> String {
        let process = Process()
        process.executableURL = Self.scripts.appendingPathComponent("ci_needs_journeys.sh")
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(changedPaths.map { $0 + "\n" }.joined().utf8))
        try input.fileHandleForWriting.close()
        let printed = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(bytes: printed, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
