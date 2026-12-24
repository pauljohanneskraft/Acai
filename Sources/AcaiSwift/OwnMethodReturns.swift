import SwiftSyntax

/// Keeps only names whose every overload agrees.
struct OwnMethodReturns {
    private enum Shape: Hashable {
        case scalar(String)
        case elements(ArrayElementType)
        case other
    }

    private(set) var scalar: [String: String] = [:]
    private(set) var elements: [String: ArrayElementType] = [:]
    /// Neither resolved here nor deferred to the post-merge pass.
    private(set) var ambiguous: Set<String> = []

    init() {}

    /// A pre-pass, so a forward-declared method is seen too.
    init(memberBlock: MemberBlockSyntax, collector: CallSiteCollector) {
        var shapes: [String: Set<Shape>] = [:]
        for item in memberBlock.members {
            guard let function = item.decl.as(FunctionDeclSyntax.self) else { continue }
            shapes[function.name.text, default: []].insert(
                shape(of: function.signature.returnClause?.type, collector: collector))
        }
        for (name, candidates) in shapes {
            guard candidates.count == 1, let only = candidates.first else {
                ambiguous.insert(name)
                continue
            }
            switch only {
            case .scalar(let type):
                scalar[name] = type
            case .elements(let type):
                elements[name] = type
            case .other:
                break
            }
        }
    }

    private func shape(of returnType: TypeSyntax?, collector: CallSiteCollector) -> Shape {
        guard let returnType else { return .other }
        if let elementType = collector.arrayElementType(from: returnType) {
            return .elements(elementType)
        }
        return collector.simpleIdentifierTypeName(from: returnType).map(Shape.scalar) ?? .other
    }
}
