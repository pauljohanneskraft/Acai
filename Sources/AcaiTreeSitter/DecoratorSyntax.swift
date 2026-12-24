import AcaiCore

/// A grammar whose decorator is an ordinary expression: `@name`, `@module.name`, `@name(args)`.
public struct DecoratorSyntax: Sendable {
    private let callType: String
    private let memberAccessType: String
    private let memberNameField: String

    /// The call node must carry its callee in a `function` field and its argument list in `arguments`.
    public init(callType: String, memberAccessType: String, memberNameField: String) {
        self.callType = callType
        self.memberAccessType = memberAccessType
        self.memberNameField = memberNameField
    }

    public func annotation(of decorator: Node, in context: SourceFileContext) -> Annotation? {
        guard let expression = decorator.namedChildren().first(where: { $0.nodeType != "comment" }) else {
            return nil
        }
        let call = expression.nodeType == callType ? expression : nil
        let callee = call?.child(byFieldName: "function") ?? expression
        let nameNode = callee.nodeType == memberAccessType ? callee.child(byFieldName: memberNameField) : nil
        let name = (nameNode ?? callee).text(in: context)
        guard !name.isEmpty else { return nil }
        return Annotation(name: name, arguments: call?.child(byFieldName: "arguments")?.argumentListText(in: context))
    }
}
