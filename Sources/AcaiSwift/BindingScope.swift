struct BindingScope {
    var propertyTypes: [String: String] = [:]
    var propertyElementTypes: [String: ArrayElementType] = [:]
    var bindings = LocalBindings()
    var methodReturns = OwnMethodReturns()
    var enclosingTypeName: String?

    func elementType(ofBinding name: String) -> ArrayElementType? {
        guard let origin = bindings[name] else { return propertyElementTypes[name] }
        guard case .elements(let type) = origin else { return nil }
        return type
    }
}
