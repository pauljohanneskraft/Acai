import Foundation
import Testing
import AcaiAppModel

@Suite("Codebase")
struct CodebaseTests {
    @Test func legacyCodebaseWithoutTheFieldDecodesAsNeverOffered() throws {
        let legacyJSON = Data("""
        {
            "id": "8C7E6B2B-8B8B-4B8B-8B8B-8B8B8B8B8B8B",
            "name": "MyLibrary",
            "directoryPath": "/Users/me/Code/MyLibrary",
            "hasArtifact": true,
            "hasParseErrors": false,
            "parseDiagnosticCount": 0
        }
        """.utf8)

        let codebase = try JSONDecoder().decode(Codebase.self, from: legacyJSON)

        #expect(codebase.guidedRoute == nil)
    }

    @Test func dismissalRoundTrips() throws {
        var codebase = Codebase(name: "MyLibrary", directoryPath: "/Users/me/Code/MyLibrary")
        codebase.guidedRoute = .dismissed

        let decoded = try JSONDecoder().decode(Codebase.self, from: JSONEncoder().encode(codebase))

        #expect(decoded.guidedRoute == .dismissed)
    }

    @Test func aProjectRoundTripsWithEveryCodebaseField() throws {
        let codebase = Codebase(
            name: "MyLibrary", directoryPath: "/Users/me/Code/MyLibrary",
            securityScopedBookmark: SecurityScopedBookmark(data: Data([1, 2])),
            managedCheckout: ManagedCheckout(refKind: .tag, lastSyncedCommitSHA: "abc"),
            hasArtifact: true, lastIndexed: Date(timeIntervalSinceReferenceDate: 10),
            indexedFingerprint: .git(headCommitSHA: "abc", isDirty: true),
            hasParseErrors: true, parseDiagnosticCount: 3,
            qualityCheck: QualityCheckConfiguration(rulesPath: "/rules.yml"),
            fileFilter: FileFilter(rules: [.init(pattern: "*.swift", syntax: .glob, action: .allow)]),
            repository: CodebaseRepositoryReference(remoteURL: URL(fileURLWithPath: "/remote.git"), ref: "v1"),
            guidedRoute: .offered, analysedRevision: "HEAD~1"
        )
        let project = Project(
            title: "P", subtitle: "S", codebases: [codebase],
            generatedDiagramIDs: [UUID()], freeformDiagramIDs: [UUID()]
        )

        let decoded = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))

        #expect(decoded == project)
    }

    @Test("A stored checkout names its ref kind in words", arguments: [
        ("branch", ManagedCheckout.RefKind.branch), ("tag", .tag)
    ])
    func refKindDecodesFromItsStoredName(name: String, kind: ManagedCheckout.RefKind) throws {
        let checkout = try JSONDecoder().decode(ManagedCheckout.self, from: Data(#"{"refKind":"\#(name)"}"#.utf8))
        #expect(checkout.refKind == kind)
    }

    @Test func aPlainLocalFolderDecodesWithNoManagedCheckoutOrPinnedRevision() throws {
        let json = Data(#"{ "name": "local", "directoryPath": "/tmp/local" }"#.utf8)

        let codebase = try JSONDecoder().decode(Codebase.self, from: json)

        #expect(codebase.managedCheckout == nil)
        #expect(codebase.analysedRevision == nil)
        #expect(codebase.pinnedRevision == nil)
    }

    @Test func aManagedCheckoutIsNeverPinnedToAnotherRevision() {
        var codebase = Codebase(name: "widgets", directoryPath: "/tmp/worktree", analysedRevision: "v1")
        #expect(codebase.pinnedRevision == "v1")
        codebase.managedCheckout = ManagedCheckout()
        #expect(codebase.pinnedRevision == nil)
    }
}
