import Foundation
import AcaiCore
import AcaiTreeSitter

// MARK: - Declarators, type references, parameters

/// The salient facts about a C/C++ declarator, recovered by unwrapping the pointer / reference /
/// array / function layers the grammar nests around the declared name.
struct CFamilyDeclarator {
    var name = ""
    var isFunction = false
    var parameters: [Parameter] = []
    var isArray = false
    /// Levels of `*` bound to the declared type; a function's own pointers belong to its return type.
    var pointerDepth = 0
    var arrayExtent: Int?
}

// MARK: - CFamilyTypeReferenceResolver

/// Parses C/C++ declarators, type references, and template parameter lists. Stateless beyond
/// `context`.
struct CFamilyTypeReferenceResolver {
    let context: SourceFileContext

    private static let declaratorNodeTypes: Set<String> = [
        "identifier", "field_identifier", "type_identifier", "qualified_identifier",
        "pointer_declarator", "reference_declarator", "array_declarator", "function_declarator",
        "parenthesized_declarator", "init_declarator", "operator_name", "destructor_name",
        "operator_cast", "template_function"
    ]

    private static let memberDeclaratorTypes: Set<String> = [
        "identifier", "field_identifier", "pointer_declarator", "array_declarator",
        "function_declarator", "init_declarator", "reference_declarator",
        "qualified_identifier", "operator_name", "destructor_name"
    ]

    /// The declarator nodes a field/global `declaration` introduces — possibly several
    /// (`int a, *b, c[3];`).
    func memberDeclarators(of node: Node) -> [Node] {
        // Exclude the `type` field: a type can itself be a `qualified_identifier`/`type_identifier`,
        // which also appears in `memberDeclaratorTypes` (needed for out-of-line `Foo::bar` names).
        let typeRange = node.child(byFieldName: "type")?.range
        return node.namedChildren().filter { child in
            Self.memberDeclaratorTypes.contains(child.nodeType ?? "") && child.range != typeRange
        }
    }

    func parseDeclarator(_ node: Node?) -> CFamilyDeclarator {
        guard let node, let nodeType = node.nodeType else { return CFamilyDeclarator() }
        switch nodeType {
        case "identifier", "field_identifier", "type_identifier", "namespace_identifier",
             "operator_name", "destructor_name", "qualified_identifier", "template_function":
            return CFamilyDeclarator(name: node.text(in: context))
        case "function_declarator":
            var info = parseDeclarator(node.child(byFieldName: "declarator"))
            info.isFunction = true
            info.parameters = parseParameterList(node.child(byFieldName: "parameters"))
            // A pointer inside the declarator binds the function itself, not its return type.
            info.pointerDepth = 0
            return info
        case "array_declarator":
            var info = parseDeclarator(childDeclarator(of: node))
            info.isArray = true
            info.arrayExtent = arrayExtent(of: node)
            return info
        case "pointer_declarator", "reference_declarator", "parenthesized_declarator":
            return unwrapped(node, nodeType: nodeType)
        case "init_declarator":
            return parseDeclarator(node.child(byFieldName: "declarator"))
        default:
            return CFamilyDeclarator(name: node.text(in: context))
        }
    }

    /// A pointer written around a declarator adds indirection; a reference or parentheses do not.
    private func unwrapped(_ node: Node, nodeType: String) -> CFamilyDeclarator {
        var info = parseDeclarator(childDeclarator(of: node))
        if nodeType == "pointer_declarator" { info.pointerDepth += 1 }
        return info
    }

    /// A fixed extent (`char[4]`), or `nil` when the bound is absent or not a plain integer literal.
    private func arrayExtent(of node: Node) -> Int? {
        guard let size = node.child(byFieldName: "size"), size.nodeType == "number_literal" else { return nil }
        return Int(size.text(in: context))
    }

    private func childDeclarator(of node: Node) -> Node? {
        node.child(byFieldName: "declarator")
            ?? node.namedChildren().first { Self.declaratorNodeTypes.contains($0.nodeType ?? "") }
    }

    // MARK: - Parameters

    func parseParameterList(_ node: Node?) -> [Parameter] {
        guard let node else { return [] }
        var parameters: [Parameter] = []
        for child in node.namedChildren() {
            switch child.nodeType {
            case "parameter_declaration", "optional_parameter_declaration":
                if let parameter = parseParameter(child) { parameters.append(parameter) }
            case "variadic_parameter_declaration":
                parameters.append(Parameter(internalName: "...", isVariadic: true))
            default:
                break
            }
        }
        return parameters
    }

    private func parseParameter(_ node: Node) -> Parameter? {
        let declarator = parseDeclarator(node.child(byFieldName: "declarator"))
        let typeRef = typeReference(from: node.child(byFieldName: "type"), declarator: declarator)
        let name = lastComponent(of: declarator.name)
        // A declarator-less, type-only parameter (`void f(int)`) has no name; skip empty/`void`.
        if name.isEmpty, typeRef == nil || typeRef?.name == "void" { return nil }
        return Parameter(internalName: name.isEmpty ? "_" : name, type: typeRef)
    }

    // MARK: - Type references

    /// Builds a `TypeReference` from a declaration's `type`, folding in the declarator's indirection.
    func typeReference(from typeNode: Node?, declarator: CFamilyDeclarator) -> TypeReference? {
        guard let typeNode, let ref = baseTypeReference(typeNode) else { return nil }
        guard declarator.isArray || declarator.pointerDepth > 0 else { return ref }
        return TypeReference(
            name: ref.name, genericArguments: ref.genericArguments,
            isOptional: ref.isOptional, isArray: ref.isArray || declarator.isArray,
            pointerDepth: declarator.pointerDepth, arrayExtent: declarator.arrayExtent
        )
    }

    func baseTypeReference(_ node: Node) -> TypeReference? {
        switch node.nodeType {
        case "struct_specifier", "union_specifier", "enum_specifier", "class_specifier":
            return node.child(byFieldName: "name").map { TypeReference(name: $0.text(in: context)) }
        default:
            return genericTypeReference(node)
        }
    }

    /// Builds a `TypeReference` from any non-record type node. A template (`std::vector<Player>`,
    /// `qualified_identifier` wrapping a `template_type`, …) is split at the first `<` into its base
    /// name (`std::vector`, matched against `collectionTypeNames`) and its arguments (`Player`).
    private func genericTypeReference(_ node: Node) -> TypeReference? {
        let full = normalizeWhitespace(node.text(in: context))
        guard !full.isEmpty else { return nil }
        guard let angle = full.firstIndex(of: "<") else {
            return TypeReference(name: full)
        }
        let base = String(full[..<angle]).trimmingCharacters(in: .whitespaces)
        let arguments = templateArguments(under: node)
        // `std::optional<T>` is C++'s optional, not a container of `T`: it holds nothing or one value.
        // Reported as `T?` so it renders and relates like every other language's nullable type,
        // instead of as an aggregation with `*` multiplicity.
        if Self.optionalTemplateNames.contains(base), let wrapped = arguments.first, arguments.count == 1 {
            return TypeReference(
                name: wrapped.name, genericArguments: wrapped.genericArguments,
                isOptional: true, isArray: wrapped.isArray)
        }
        return TypeReference(name: base, genericArguments: arguments)
    }

    private static let optionalTemplateNames: Set<String> = ["optional", "std::optional"]

    private func templateArguments(under node: Node) -> [TypeReference] {
        guard let list = node.firstDescendant(withType: "template_argument_list") else { return [] }
        var arguments: [TypeReference] = []
        for arg in list.namedChildren() {
            // A template argument is usually a `type_descriptor` wrapping the type, but the grammar
            // also yields bare type nodes; handle both.
            let typeNode = arg.nodeType == "type_descriptor"
                ? (arg.child(byFieldName: "type") ?? arg.namedChildren().first)
                : arg
            if let typeNode, let ref = baseTypeReference(typeNode) {
                arguments.append(ref)
            }
        }
        return arguments
    }

    // MARK: - Template parameters

    func templateParameters(_ node: Node) -> [GenericParameter] {
        guard let list = node.child(byFieldName: "parameters") else { return [] }
        var parameters: [GenericParameter] = []
        for child in list.namedChildren() {
            switch child.nodeType {
            case "type_parameter_declaration", "optional_type_parameter_declaration",
                 "variadic_type_parameter_declaration":
                if let nameNode = child.namedChildren().first(where: { $0.nodeType == "type_identifier" }) {
                    parameters.append(GenericParameter(name: nameNode.text(in: context)))
                }
            case "parameter_declaration", "optional_parameter_declaration":
                let info = parseDeclarator(child.child(byFieldName: "declarator"))
                if !info.name.isEmpty { parameters.append(GenericParameter(name: info.name)) }
            default:
                break
            }
        }
        return parameters
    }

    // MARK: - Helpers

    /// The final component of a possibly-qualified name (`std::string` → `string`, `Foo::bar` → `bar`).
    func lastComponent(of name: String) -> String {
        guard let range = name.range(of: "::", options: .backwards) else { return name }
        return String(name[range.upperBound...])
    }

    func normalizeWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .joined(separator: " ")
    }
}
