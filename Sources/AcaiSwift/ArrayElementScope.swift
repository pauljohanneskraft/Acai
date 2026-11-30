/// The element-type lookups an iteration closure's single parameter resolves against: the enclosing
/// type's array-typed properties and array-returning methods, the current body's array-typed
/// parameters and locals, and every name already known to be local.
struct ArrayElementScope {
    var properties: [String: String] = [:]
    var parameters: [String: String] = [:]
    var locals: [String: String] = [:]
    var methodReturns: [String: String] = [:]
    var enclosingTypeName: String?
    var knownLocalNames: Set<String> = []

    /// Locals shadow parameters, which shadow the enclosing type's properties.
    func elementType(ofBinding name: String) -> String? {
        locals[name] ?? parameters[name] ?? properties[name]
    }
}
