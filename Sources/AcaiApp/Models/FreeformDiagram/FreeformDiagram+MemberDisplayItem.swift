import AcaiRender

extension FreeformDiagram.Node.Member {
    /// The row this member draws as everywhere else in the app — an access-level icon plus
    /// the same UML-symbol-prefixed text a generated diagram's member rows use.
    var displayItem: MemberDisplayItem {
        MemberDisplayItem(
            id: id.uuidString,
            text: "\(accessLevel.umlSymbol) \(displayString)",
            isStatic: isStatic,
            isAbstract: isAbstract,
            accessLevel: accessLevel
        )
    }
}
