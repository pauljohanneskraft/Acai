import AcaiCore

struct LocalBindings {
    private(set) var origins: [String: LocalBindingOrigin]
    private var enclosingScopes: [[String: LocalBindingOrigin]] = []

    init(_ origins: [String: LocalBindingOrigin] = [:]) {
        self.origins = origins
    }

    subscript(name: String) -> LocalBindingOrigin? {
        origins[name]
    }

    var names: Set<String> {
        Set(origins.keys)
    }

    var deferredOrigins: [String: CallReceiver] {
        origins.compactMapValues { origin in
            guard case .deferred(let receiver) = origin else { return nil }
            return receiver
        }
    }

    /// A binding of unproven type hides the same-named property.
    func receiverTypes(over propertyTypes: [String: String]) -> [String: String] {
        var types = propertyTypes
        for (name, origin) in origins {
            types[name] = origin.receiverTypeName
        }
        return types
    }

    mutating func bind(_ name: String, to origin: LocalBindingOrigin) {
        origins[name] = origin
    }

    mutating func bind(_ origins: [String: LocalBindingOrigin]) {
        self.origins.merge(origins) { $1 }
    }

    mutating func bind(_ names: Set<String>, to origin: LocalBindingOrigin) {
        for name in names {
            origins[name] = origin
        }
    }

    mutating func enterScope() {
        enclosingScopes.append(origins)
    }

    mutating func exitScope() {
        guard let enclosing = enclosingScopes.popLast() else { return }
        origins = enclosing
    }

    mutating func resetToEnclosingScope() {
        guard let enclosing = enclosingScopes.last else { return }
        origins = enclosing
    }
}
