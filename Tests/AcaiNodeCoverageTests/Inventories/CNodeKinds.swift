struct CNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(extracted: extracted, ignored: ignored, notDeclarations: notDeclarations)
    }

    private var extracted: [String: ExtractedKind] {
        [
            // Named without a body is a type reference; a body without a name is a typedef's half.
            "struct_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "field_declaration_list"]
            ),
            "enum_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "enumerator_list"]
            ),
            "type_definition": .init(name: NamePath(.chain("declarator"))),
            "enumerator": .init(name: NamePath(.field("name"))),
            "field_declaration": .init(name: NamePath(.chain("declarator")), requiredFields: ["declarator"]),
            "function_definition": .init(name: NamePath(.chain("declarator"))),
            "declaration": .init(
                name: NamePath(.chain("declarator")),
                requiredFields: ["declarator"],
                ignoredInside: [
                    "function_definition": "A local is not a member; its writes and calls are read instead."
                ]
            )
        ]
    }

    private var ignored: [String: String] {
        [
            "preproc_include": "Module attribution works from file paths, so includes are read for nothing.",
            "system_lib_string": "The header named by an `#include`, which is read for nothing.",
            "init_declarator": "A declarator's name site, reached through the `declaration` that holds it.",
            "parameter_declaration": "A parameter belongs to its function's signature.",
            "array_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "pointer_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "function_declarator": "Part of a declarator chain, reached through the definition it names."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "argument_list", "assignment_expression", "binary_expression", "call_expression", "comment",
            "compound_statement", "else_clause", "enumerator_list", "expression_statement",
            "field_declaration_list", "field_expression", "field_identifier", "for_statement", "identifier",
            "if_statement", "number_literal", "parameter_list", "parenthesized_expression", "primitive_type",
            "return_statement", "sizeof_expression", "storage_class_specifier", "translation_unit",
            "type_descriptor", "type_identifier", "type_qualifier", "update_expression"
        ]
    }
}
