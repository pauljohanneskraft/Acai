import AcaiCore

struct ArrayElementType: Hashable {
    let name: String
    var isOptional = false

    var unwrapped: ArrayElementType {
        ArrayElementType(name: name)
    }
}

enum ArrayElementResolution {
    /// `isChained` when the expression sits inside an optional chain (`items?.filter {…}`).
    case known(ArrayElementType, isChained: Bool)
    /// The array itself, not its element.
    case deferred(MemberChain, isChained: Bool)

    var unwrapped: ArrayElementResolution {
        switch self {
        case .known(let type, let isChained):
            return .known(type.unwrapped, isChained: isChained)
        case .deferred(let chain, let isChained):
            return .deferred(chain.appending(.unwrapped), isChained: isChained)
        }
    }

    var chained: ArrayElementResolution {
        switch self {
        case .known(let type, _):
            return .known(type.unwrapped, isChained: true)
        case .deferred(let chain, _):
            return .deferred(chain.appending(.unwrapped), isChained: true)
        }
    }

    var coalesced: ArrayElementResolution {
        switch self {
        case .known(let type, _):
            return .known(type.unwrapped, isChained: false)
        case .deferred(let chain, _):
            return .deferred(chain.appending(.unwrapped), isChained: false)
        }
    }

    /// An `Optional` array's `map` is `Optional.map`.
    var asSequence: ArrayElementResolution? {
        if case .known(let type, _) = self, type.isOptional {
            return nil
        }
        return self
    }
}
