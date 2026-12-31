import AcaiGit

extension ManagedCheckout.RefKind {
    init(_ kind: GitCheckout.Ref.Kind) {
        switch kind {
        case .branch:
            self = .branch
        case .tag:
            self = .tag
        }
    }

    var gitRefKind: GitCheckout.Ref.Kind {
        switch self {
        case .branch:
            .branch
        case .tag:
            .tag
        }
    }
}
