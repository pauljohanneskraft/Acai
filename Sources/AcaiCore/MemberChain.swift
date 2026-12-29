/// A path of member accesses from a type, such as `store.items()` followed to one of its elements.
public struct MemberChain: Codable, Equatable, Hashable, Sendable {
    public enum Step: Codable, Equatable, Hashable, Sendable {
        case property(String)
        case call(String)
        case tupleElement(Int)
        /// An element of an array; an optional array has none until it is `unwrapped`.
        case element
        case unwrapped
    }

    /// `nil` starts at the type that declares the call site.
    public var rootTypeName: String?
    public var steps: [Step]

    public init(rootTypeName: String? = nil, steps: [Step] = []) {
        self.rootTypeName = rootTypeName
        self.steps = steps
    }

    public func appending(_ step: Step) -> MemberChain {
        MemberChain(rootTypeName: rootTypeName, steps: steps + [step])
    }
}

extension CallReceiver {
    /// The path a deferred receiver stands for; `nil` for one that names its type or has none.
    public var deferredChain: MemberChain? {
        switch self {
        case .propertyChain(let headTypeName, let hops):
            return MemberChain(rootTypeName: headTypeName, steps: hops.map(MemberChain.Step.property))
        case .ownProperty(let propertyName, let remainingHops):
            return MemberChain(steps: ([propertyName] + remainingHops).map(MemberChain.Step.property))
        case .ownMethodReturn(let methodName, let remainingHops):
            return MemberChain(steps: [.call(methodName)] + remainingHops.map(MemberChain.Step.property))
        case .memberChain(let chain):
            return chain
        case .selfDispatch, .type, .free, .unknown, .unresolvedTypeName:
            return nil
        }
    }
}
