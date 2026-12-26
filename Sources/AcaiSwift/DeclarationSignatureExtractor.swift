import SwiftSyntax
import AcaiCore

/// Extracts the language-level annotations shared by every Swift declaration — access level,
/// modifiers, attributes, generic parameters, and function signatures (parameters / return type).
/// Composes a `TypeReferenceExtractor` for the type-shaped pieces.
struct DeclarationSignatureExtractor {

    private let typeReferences = TypeReferenceExtractor()

    // MARK: - Access Level

    /// Access level of a Swift declaration; defaults to `internal` when no explicit modifier is
    /// present (language-specific — e.g. Kotlin defaults to `public` — hence living in `AcaiSwift`).
    func extractAccessLevel(from modifiers: DeclModifierListSyntax) -> AccessLevel {
        explicitAccessLevel(in: modifiers) ?? .internal
    }

    /// A type without an access modifier takes that of the extension it is declared directly in.
    func extractTypeAccessLevel(from node: some WithModifiersSyntax) -> AccessLevel {
        if let explicit = explicitAccessLevel(in: node.modifiers) { return explicit }
        let enclosing = sequence(first: Syntax(node), next: \.parent).dropFirst()
            .first { $0.asProtocol(DeclGroupSyntax.self) != nil }
        return enclosing?.as(ExtensionDeclSyntax.self)
            .flatMap { explicitAccessLevel(in: $0.modifiers) } ?? .internal
    }

    private func explicitAccessLevel(in modifiers: DeclModifierListSyntax) -> AccessLevel? {
        // Skip setter-scoped modifiers (`private(set)` etc.) — see `extractSetAccessLevel`.
        for modifier in modifiers where modifier.detail == nil {
            if let level = accessLevel(for: modifier.name.tokenKind) {
                return level
            }
        }
        return nil
    }

    func extractSetAccessLevel(from modifiers: DeclModifierListSyntax) -> AccessLevel? {
        for modifier in modifiers where modifier.detail?.detail.text == "set" {
            if let level = accessLevel(for: modifier.name.tokenKind) {
                return level
            }
        }
        return nil
    }

    private func accessLevel(for tokenKind: TokenKind) -> AccessLevel? {
        switch tokenKind {
        case .keyword(.public):
            return .public
        case .keyword(.open):
            return .open
        case .keyword(.internal):
            return .internal
        case .keyword(.private):
            return .private
        case .keyword(.fileprivate):
            return .filePrivate
        case .keyword(.package):
            return .packagePrivate
        default:
            return nil
        }
    }

    // MARK: - Modifiers

    private let keywordToModifier: [Keyword: Modifier] = [
        .static: .static, .class: .class, .final: .final,
        .override: .override, .mutating: .mutating,
        .nonmutating: .nonmutating, .lazy: .lazy,
        .weak: .weak, .unowned: .unowned,
        .optional: .optional, .required: .required,
        .convenience: .convenience, .nonisolated: .nonisolated,
        .consuming: .consuming, .borrowing: .borrowing
    ]

    func extractModifiers(from modifiers: DeclModifierListSyntax) -> [Modifier] {
        modifiers.compactMap { modifier in
            guard case .keyword(let keyword) = modifier.name.tokenKind else {
                return nil
            }
            return keywordToModifier[keyword]
        }
    }

    // MARK: - Generic Parameters

    func extractGenericParameters(
        from clause: GenericParameterClauseSyntax?,
        whereClause: GenericWhereClauseSyntax? = nil
    ) -> [GenericParameter] {
        var params: [GenericParameter] = (clause?.parameters.map { param in
            var constraints: [GenericConstraint] = []
            if let inheritedType = param.inheritedType {
                constraints.append(
                    GenericConstraint(
                        kind: .conformance,
                        type: typeReferences.extractTypeReference(from: inheritedType)
                    )
                )
            }
            return GenericParameter(name: param.name.text, constraints: constraints)
        }) ?? []

        guard let whereClause else { return params }
        // `T.Element: P` bounds the associated type, not `T`, so it becomes a parameter of its own.
        for (name, constraint) in extractWhereConstraints(whereClause) {
            if let idx = params.firstIndex(where: { $0.name == name }) {
                params[idx].constraints.append(constraint)
            } else {
                params.append(GenericParameter(name: name, constraints: [constraint]))
            }
        }
        return params
    }

    /// Same-type requirements (`T == Int`) state an equality rather than a bound, so they are skipped.
    func extractWhereConstraints(
        _ whereClause: GenericWhereClauseSyntax
    ) -> [(name: String, constraint: GenericConstraint)] {
        whereClause.requirements.compactMap { requirement in
            guard case .conformanceRequirement(let conformance) = requirement.requirement else { return nil }
            return (
                conformance.leftType.trimmedDescription,
                GenericConstraint(
                    kind: .conformance,
                    type: typeReferences.extractTypeReference(from: conformance.rightType))
            )
        }
    }

    func extractAssociatedType(from node: AssociatedTypeDeclSyntax) -> GenericParameter {
        var constraints: [GenericConstraint] = []
        if let inheritance = node.inheritanceClause {
            for inherited in inheritance.inheritedTypes {
                constraints.append(
                    GenericConstraint(
                        kind: .conformance, type: typeReferences.extractTypeReference(from: inherited.type)))
            }
        }
        if let whereClause = node.genericWhereClause {
            constraints.append(contentsOf: extractWhereConstraints(whereClause).map(\.constraint))
        }
        return GenericParameter(name: node.name.text, constraints: constraints)
    }

    // MARK: - Attributes

    func extractAttributes(from attributes: AttributeListSyntax) -> [Annotation] {
        attributes.compactMap { element in
            element.as(AttributeSyntax.self).map(annotation(from:))
        }
    }

    private func annotation(from attribute: AttributeSyntax) -> Annotation {
        let type = attribute.attributeName
        let name = type.as(IdentifierTypeSyntax.self)?.name.text
            ?? type.as(MemberTypeSyntax.self)?.name.text
            ?? type.trimmedDescription
        let arguments = attribute.arguments?.trimmedDescription
        return Annotation(name: name, arguments: arguments?.isEmpty == false ? arguments : nil)
    }

    // MARK: - Function Signature

    func extractParameters(from parameterClause: FunctionParameterClauseSyntax) -> [Parameter] {
        parameterClause.parameters.map { param in
            extractParameter(from: param)
        }
    }

    func extractParameter(from param: FunctionParameterSyntax) -> Parameter {
        let externalName: String? = {
            if let firstName = param.firstName.tokenKind == .wildcard ? nil : param.firstName.text,
               firstName != param.secondName?.text {
                return firstName
            }
            return param.firstName.tokenKind == .wildcard ? nil : param.firstName.text
        }()

        let internalName = param.secondName?.text ?? param.firstName.text

        let typeRef: TypeReference? = typeReferences.extractTypeReference(from: param.type)

        let defaultValue = param.defaultValue?.value.trimmedDescription

        let isVariadic = param.ellipsis != nil

        var modifiers: [Modifier] = []
        for specifier in param.modifiers {
            switch specifier.name.tokenKind {
            case .keyword(.consuming):
                modifiers.append(.consuming)
            case .keyword(.borrowing):
                modifiers.append(.borrowing)
            default:
                break
            }
        }

        return Parameter(
            externalName: externalName,
            internalName: internalName,
            type: typeRef,
            defaultValue: defaultValue,
            isVariadic: isVariadic,
            modifiers: modifiers
        )
    }

    func extractReturnType(from returnClause: ReturnClauseSyntax?) -> TypeReference? {
        guard let returnClause else { return nil }
        let ref = typeReferences.extractTypeReference(from: returnClause.type)
        if ref.name == "Void" { return nil }
        return ref
    }
}
