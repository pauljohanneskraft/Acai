import Foundation
import Testing
import AcaiTestSupport
@testable import AcaiCore

/// Every way a test can end up reading or writing the developer's own `~/.acai` instead of a
/// directory of its own. A construction is safe when it is handed somewhere to put its analyses;
/// a file that deliberately exercises the defaults redirects the whole process first, which is
/// what `redirectsTheProcess` looks for.
struct RealStoreReach {
    struct Site {
        let file: String
        let line: Int
        let source: String
    }

    /// Spellings that resolve to `AcaiConstants`' base directory with nothing injected.
    private let defaultedExpressions = [
        "AnalysisStore.standard",
        "AnalysisStore()",
        "AcaiConstants.standard.analysisDirectory",
        "AcaiConstants.standard.baseDirectory",
        "ToolRegistry.standard"
    ]

    /// A production singleton handed to a collaborator without naming its type — `on: .standard`
    /// reaches the same shared store as the spellings above, and reads as harmless.
    private let implicitDefaultArguments = [": .standard", "(.standard"]

    /// Initializers that fall back to the shared store unless told otherwise, each with the
    /// argument that tells it otherwise.
    private let injectableInitializers = [
        (callee: "ProjectStore(", argument: "baseDir:"),
        (callee: "AnalysisSnapshotCache(", argument: "store:"),
        (callee: "ToolRegistry(", argument: "cache:")
    ]

    let directory: URL
    /// Files allowed to reach the defaults because they are what proves the redirection works.
    let exemptFileNames: Set<String>

    var sites: [Site] {
        guard let walker = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil) else { return [] }
        var found: [Site] = []
        for case let url as URL in walker where url.pathExtension == "swift" {
            guard !exemptFileNames.contains(url.lastPathComponent),
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  !redirectsTheProcess(text) else { continue }
            found += sites(in: text, of: url)
        }
        return found.sorted { ($0.file, $0.line) < ($1.file, $1.line) }
    }

    private func redirectsTheProcess(_ text: String) -> Bool {
        text.contains("TemporaryAcaiHome")
    }

    private func sites(in text: String, of url: URL) -> [Site] {
        let lines = text.components(separatedBy: "\n").map(uncommented)
        var found: [Site] = []
        var insideLiteral = false
        for (offset, line) in lines.enumerated() {
            let opensOrCloses = line.components(separatedBy: "\"\"\"").count - 1
            defer { if opensOrCloses % 2 == 1 { insideLiteral.toggle() } }
            guard !insideLiteral else { continue }
            let site = { Site(file: url.lastPathComponent, line: offset + 1, source: line.trimmed) }
            if defaultedExpressions.contains(where: { line.mentions($0) })
                || implicitDefaultArguments.contains(where: line.contains) {
                found.append(site())
                continue
            }
            for initializer in injectableInitializers
            where line.mentions(initializer.callee)
                && !argumentList(from: lines, at: offset, callee: initializer.callee)
                    .contains(initializer.argument) {
                found.append(site())
            }
        }
        return found
    }

    /// The call's arguments, continuing onto later lines until the parentheses balance, so a
    /// multi-line initializer is judged on its whole argument list.
    private func argumentList(from lines: [String], at offset: Int, callee: String) -> String {
        guard let start = lines[offset].range(of: callee) else { return "" }
        var depth = 0
        var arguments = ""
        for line in lines[offset...] {
            let text = line == lines[offset] ? String(line[start.upperBound...]) : line
            for character in text {
                if character == "(" { depth += 1 }
                if character == ")" {
                    if depth == 0 { return arguments }
                    depth -= 1
                }
                arguments.append(character)
            }
            arguments.append("\n")
        }
        return arguments
    }

    private func uncommented(_ line: String) -> String {
        guard let comment = line.range(of: "//") else { return line }
        return String(line[line.startIndex..<comment.lowerBound])
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespaces) }

    /// Whether `expression` occurs other than as the tail of a longer identifier, so a test named
    /// `derivesItsAnalysisStore()` is not read as a default-constructed `AnalysisStore()`.
    func mentions(_ expression: String) -> Bool {
        var searched = startIndex..<endIndex
        while let found = range(of: expression, range: searched) {
            let preceding = found.lowerBound == startIndex ? nil : self[index(before: found.lowerBound)]
            if preceding.map({ !$0.isLetter && !$0.isNumber && $0 != "_" }) ?? true { return true }
            searched = found.upperBound..<endIndex
        }
        return false
    }
}

@Suite("Real-store isolation")
struct RealStoreIsolationTests {
    @Test func noTestSourceResolvesTheStoreFromTheRealHome() {
        let reach = RealStoreReach(
            directory: testsDirectory,
            exemptFileNames: [URL(fileURLWithPath: #filePath).lastPathComponent])
        let sites = reach.sites
        let listing = sites.map { "\($0.file):\($0.line): \($0.source)" }.joined(separator: "\n")
        #expect(sites.isEmpty, """
            These test sources resolve the analysis store from the defaults, so they write the \
            developer's own ~/.acai. Pass a directory of their own, or hold \
            TemporaryAcaiHome.current to redirect the process:
            \(listing)
            """)
    }

    @Test func nothingReachedTheRealStoreWhileThisRunHasBeenGoing() throws {
        let home = TemporaryAcaiHome.current
        let real = AcaiConstants.standard.defaultBaseDirectory
            .appendingPathComponent("analysis", isDirectory: true)
        let written = (try? FileManager.default.contentsOfDirectory(
            at: real, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .filter { url in
                let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate
                return (modified ?? .distantPast) >= home.startedAt
            } ?? []

        #expect(written.isEmpty, """
            Something wrote into the real store at \(real.path) during this run. \
            Whatever produced these resolves its store from the defaults instead of a directory of \
            its own:
            \(written.map(\.lastPathComponent).sorted().joined(separator: "\n"))
            """)
    }

    @Test func theScanSeesASourceThatReachesTheRealStore() throws {
        let probe = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: probe) }
        try """
            let store = AnalysisStore.standard
            let viewModel = ProjectStore(analysisStore: store)
            let cache = AnalysisSnapshotCache()
            let value = try await call("acai_analyze", on: ToolRegistry.standard, path: dir)
            let other = try await call("acai_metrics", on: .standard, path: dir)
            func derivesItsAnalysisStore() {}
            """.write(to: probe.appendingPathComponent("Probe.swift"), atomically: true, encoding: .utf8)

        let sites = RealStoreReach(directory: probe, exemptFileNames: []).sites
        #expect(sites.map(\.line) == [1, 2, 3, 4, 5])
    }

    @Test func theScanAcceptsAnInjectedDirectoryAndARedirectedProcess() throws {
        let probe = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: probe) }
        try """
            let store = ProjectStore(
                baseDir: dir,
                diagramWriter: writer
            )
            let cache = AnalysisSnapshotCache(store: AnalysisStore(directory: dir))
            // AnalysisStore.standard is named only in prose here.
            """.write(to: probe.appendingPathComponent("Injected.swift"), atomically: true, encoding: .utf8)
        try """
            let home = TemporaryAcaiHome.current
            let store = AnalysisStore.standard
            """.write(to: probe.appendingPathComponent("Redirected.swift"), atomically: true, encoding: .utf8)
        try #"""
            let fixture = """
                let store = AnalysisStore.standard
                let registry = ToolRegistry.standard
                """
            """#.write(to: probe.appendingPathComponent("Fixture.swift"), atomically: true, encoding: .utf8)

        #expect(RealStoreReach(directory: probe, exemptFileNames: []).sites.isEmpty)
    }

    private var testsDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("acai-real-store-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
