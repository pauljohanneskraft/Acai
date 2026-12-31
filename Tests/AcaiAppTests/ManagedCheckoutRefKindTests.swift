import AcaiGit
import Testing
@testable import AcaiApp

@Suite("Managed checkout ref kind")
struct ManagedCheckoutRefKindTests {
    @Test(arguments: [(ManagedCheckout.RefKind.branch, GitCheckout.Ref.Kind.branch), (.tag, .tag)])
    func mapsToAndFromGit(stored: ManagedCheckout.RefKind, git: GitCheckout.Ref.Kind) {
        #expect(stored.gitRefKind == git)
        #expect(ManagedCheckout.RefKind(git) == stored)
    }
}
