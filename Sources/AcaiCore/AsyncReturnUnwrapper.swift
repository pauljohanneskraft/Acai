/// Reports an async member's payload in place of the wrapper type its language makes it name.
public struct AsyncReturnUnwrapper: Sendable, Equatable, Hashable {
    public let wrapperNames: Set<String>
    public let unwrapsOptionalWrapper: Bool

    public init(wrapperNames: Set<String>, unwrapsOptionalWrapper: Bool = false) {
        self.wrapperNames = wrapperNames
        self.unwrapsOptionalWrapper = unwrapsOptionalWrapper
    }

    public func unwrapped(_ reference: TypeReference?) -> TypeReference? {
        guard let reference,
              wrapperNames.contains(reference.name),
              unwrapsOptionalWrapper || !reference.isOptional,
              !reference.isArray,
              reference.genericArguments.count == 1
        else { return reference }
        return reference.genericArguments[0]
    }
}
