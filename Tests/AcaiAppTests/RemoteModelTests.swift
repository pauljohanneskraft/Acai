import Foundation
import Testing
@testable import AcaiApp

@Suite("Host-neutral remote model")
struct RemoteModelTests {
    private let gitHubURL = URL(string: "https://github.com/acme/widgets.git")!
    private let gitLabURL = URL(string: "https://gitlab.example.com/team/widgets.git")!

    @Test func gitHubIsRecognisedFromTheRemoteURLAndEverythingElseIsGeneric() {
        #expect(RemoteHost(remoteURL: gitHubURL) == .github(owner: "acme", repo: "widgets"))
        #expect(RemoteHost(remoteURL: URL(string: "https://GitHub.com/acme/widgets")!)
            == .github(owner: "acme", repo: "widgets"))
        #expect(RemoteHost(remoteURL: gitLabURL) == .generic)
        #expect(RemoteHost(remoteURL: URL(fileURLWithPath: "/tmp/repo")) == .generic)
        #expect(RemoteHost(remoteURL: URL(string: "https://github.com/acme")!) == .generic)
    }

    @Test func aGitHubTokenIsOnlyEverSentToGitHub() {
        let credential = GitHubCredential.personalAccessToken("secret")

        let gitHub = RemoteEndpoint(remoteURL: gitHubURL, gitHubCredential: credential)
        #expect(gitHub.transportURL.user == "x-access-token")
        #expect(gitHub.transportURL.password == "secret")
        #expect(gitHub.remoteURL == gitHubURL)

        let gitLab = RemoteEndpoint(remoteURL: gitLabURL, gitHubCredential: credential)
        #expect(gitLab.transportURL == gitLabURL)

        let signedOut = RemoteEndpoint(remoteURL: gitHubURL, gitHubCredential: nil)
        #expect(signedOut.transportURL == gitHubURL)
    }

    @Test func remoteDisplayNameIsHostAndPathWithoutTheGitSuffix() {
        #expect(CodebaseRepositoryReference(remoteURL: gitLabURL, ref: "main").remoteDisplayName
            == "gitlab.example.com/team/widgets")
        #expect(CodebaseRepositoryReference(remoteURL: URL(fileURLWithPath: "/srv/repo.git"), ref: "main")
            .remoteDisplayName == "/srv/repo")
    }

    @Test func typedAddressesAreValidatedBeforeAnythingIsFetched() {
        #expect(RemoteAddress(text: " https://gitlab.example.com/team/widgets.git ").result == .success(gitLabURL))
        #expect(RemoteAddress(text: "/srv/repo").result == .success(URL(fileURLWithPath: "/srv/repo")))
        #expect(RemoteAddress(text: "").result == .failure(.empty))
        #expect(RemoteAddress(text: "git@github.com:acme/widgets.git").result == .failure(.unsupportedScheme))
        #expect(RemoteAddress(text: "ssh://git@host/repo.git").result == .failure(.unsupportedScheme))
        #expect(RemoteAddress(text: "https://user:token@host/repo.git").result == .failure(.containsCredentials))
        #expect(RemoteAddress(text: "https://").result == .failure(.malformed))
    }

    @Test func onlyAReportedSizeOverTheThresholdWarrantsAWarning() {
        let policy = CloneSizePolicy(thresholdKilobytes: 100)
        #expect(policy.warrantsWarning(sizeKilobytes: 101))
        #expect(!policy.warrantsWarning(sizeKilobytes: 100))
        #expect(!policy.warrantsWarning(sizeKilobytes: nil))
    }

    @Test func twoSpellingsOfOneRemoteAreOneRepository() {
        let plain = Codebase(
            name: "a", directoryPath: "/a",
            repository: CodebaseRepositoryReference(
                remoteURL: URL(string: "https://github.com/acme/widgets")!, ref: "main"))
        let suffixed = Codebase(
            name: "b", directoryPath: "/b",
            repository: CodebaseRepositoryReference(remoteURL: gitHubURL, ref: "dev"))

        let entries = RepositoryIndex(projects: [Project(title: "P", subtitle: "", codebases: [plain, suffixed])])
            .entries()

        #expect(entries.count == 1)
        #expect(entries.first?.codebases.count == 2)
    }
}
