/// What a body walk wants from a node.
struct NodeRoles: OptionSet, Sendable {
    let rawValue: UInt8

    static let call = NodeRoles(rawValue: 1 << 0)
    static let localBinding = NodeRoles(rawValue: 1 << 1)
    static let assignment = NodeRoles(rawValue: 1 << 2)
    static let fieldName = NodeRoles(rawValue: 1 << 3)
    static let typeName = NodeRoles(rawValue: 1 << 4)
    static let branch = NodeRoles(rawValue: 1 << 5)
    static let declaration = NodeRoles(rawValue: 1 << 6)
}

/// The grammar node types that play each role in one walk; `calls` is `nil` when any named node may be one.
struct NodeRoleTypes {
    var calls: Set<String>? = []
    var localBindings: Set<String> = []
    var assignments: Set<String> = []
    var fieldNames: Set<String> = []
    var branches: Set<String> = []
    var declarations: Set<String> = []
    var includesTypeNames = false

    func roles(ofType type: String, isNamed: Bool) -> NodeRoles {
        var roles: NodeRoles = []
        if isNamed {
            if calls?.contains(type) ?? true { roles.insert(.call) }
            if localBindings.contains(type) { roles.insert(.localBinding) }
            if assignments.contains(type) { roles.insert(.assignment) }
        }
        if fieldNames.contains(type) { roles.insert(.fieldName) }
        if branches.contains(type) { roles.insert(.branch) }
        if declarations.contains(type) { roles.insert(.declaration) }
        if includesTypeNames, type.hasSuffix("identifier") { roles.insert(.typeName) }
        return roles
    }
}

/// Classifies each grammar symbol once, so a walk builds no `String` per node to compare its type.
final class NodeRoleTable {
    private let types: NodeRoleTypes
    private var rolesBySymbol: [NodeRoles?] = []

    init(_ types: NodeRoleTypes) {
        self.types = types
    }

    func roles(of node: Node) -> NodeRoles {
        let symbol = node.symbol
        if symbol < rolesBySymbol.count, let known = rolesBySymbol[symbol] { return known }
        if symbol >= rolesBySymbol.count {
            rolesBySymbol += Array(repeating: nil, count: symbol + 1 - rolesBySymbol.count)
        }
        let roles = types.roles(ofType: node.nodeType ?? "", isNamed: node.isNamed)
        rolesBySymbol[symbol] = roles
        return roles
    }
}
