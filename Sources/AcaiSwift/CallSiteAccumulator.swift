import AcaiCore

/// Grouped into one value so resetting a body's state is a single assignment.
struct CallSiteAccumulator {
    var pendingCallSites: [CallSite] = []
    var pendingAssignments: [VariableAssignment] = []
    var pendingFieldReads: [FieldAccess] = []
    var pendingDeferredFieldReads: [FieldAccess] = []
    var fieldReadScope = FieldReadScope()
    var propertyMap: [String: String] = [:]
    /// An array's element is a receiver only through an iteration closure's parameter.
    var arrayElementPropertyMap: [String: ArrayElementType] = [:]
    var bindings = LocalBindings()
    var enclosingTypeName: String?

    var receiverMap: [String: String] {
        bindings.receiverTypes(over: propertyMap)
    }
}
