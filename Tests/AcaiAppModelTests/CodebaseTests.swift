import Foundation
import Testing
import AcaiAppModel

@Suite("Codebase")
struct CodebaseTests {
    private let bookmark = SecurityScopedBookmark(data: Data([1, 2]))
    private let repository = CodebaseRepositoryReference(remoteURL: URL(fileURLWithPath: "/remote.git"), ref: "v1")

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
        var codebase = Codebase(name: "MyLibrary", directoryPath: "/Users/me/Code/MyLibrary")
        codebase.securityScopedBookmark = bookmark
        codebase.managedCheckout = ManagedCheckout(refKind: .tag, lastSyncedCommitSHA: "abc")
        codebase.hasArtifact = true
        codebase.lastIndexed = Date(timeIntervalSinceReferenceDate: 10)
        codebase.indexedFingerprint = .git(headCommitSHA: "abc", isDirty: true)
        codebase.hasParseErrors = true
        codebase.parseDiagnosticCount = 3
        codebase.qualityCheck = QualityCheckConfiguration(rulesPath: "/rules.yml")
        codebase.fileFilter = FileFilter(rules: [.init(pattern: "*.swift", syntax: .glob, action: .allow)])
        codebase.repository = repository
        codebase.guidedRoute = .offered
        codebase.analysedRevision = "HEAD~1"
        let project = Project(
            title: "P", subtitle: "S", codebases: [codebase],
            generatedDiagramIDs: [UUID()], freeformDiagramIDs: [UUID()]
        )

        let decoded = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))

        #expect(decoded == project)
    }

    @Test func theInitializersKeepEveryValue() {
        let date = Date(timeIntervalSinceReferenceDate: 10)
        let checkout = ManagedCheckout(refKind: .tag, lastSyncedCommitSHA: "abc", lastSyncedAt: date)
        #expect(checkout.refKind == .tag)
        #expect(checkout.lastSyncedCommitSHA == "abc")
        #expect(checkout.lastSyncedAt == date)

        var expected = Codebase(name: "a", directoryPath: "/a")
        expected.securityScopedBookmark = bookmark
        expected.managedCheckout = checkout
        expected.hasArtifact = true
        expected.lastIndexed = date
        expected.repository = repository
        expected.analysedRevision = "v1"
        let codebase = Codebase(
            id: expected.id, name: "a", directoryPath: "/a", securityScopedBookmark: bookmark,
            managedCheckout: checkout, hasArtifact: true, lastIndexed: date, repository: repository,
            analysedRevision: "v1"
        )
        #expect(codebase == expected)

        let ids = [UUID(), UUID(), UUID()]
        let project = Project(
            id: ids[0], title: "P", subtitle: "S", codebases: [codebase],
            generatedDiagramIDs: [ids[1]], freeformDiagramIDs: [ids[2]]
        )
        #expect(project.id == ids[0])
        #expect(project.codebases == [codebase])
        #expect(project.generatedDiagramIDs == [ids[1]])
        #expect(project.freeformDiagramIDs == [ids[2]])

        let check = QualityCheckConfiguration(rulesPath: "/rules.yml", securityScopedBookmark: bookmark)
        #expect(check.securityScopedBookmark == bookmark)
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
