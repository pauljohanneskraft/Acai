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
    case ownProperty(String)

    var unwrapped: ArrayElementResolution {
        switch self {
        case .known(let type, let isChained):
            return .known(type.unwrapped, isChained: isChained)
        case .ownProperty:
            return self
        }
    }

    var chained: ArrayElementResolution {
        switch self {
        case .known(let type, _):
            return .known(type.unwrapped, isChained: true)
        case .ownProperty:
            return self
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
