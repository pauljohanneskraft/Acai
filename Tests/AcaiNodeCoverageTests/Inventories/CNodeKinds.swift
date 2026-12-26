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
            "type_definition": .init(name: NamePath(.chain("declarator")), foldsIntoNamesake: true),
            "enumerator": .init(name: NamePath(.field("name"))),
            "field_declaration": .init(name: NamePath(.chain("declarator")), requiredFields: ["declarator"]),
            "function_definition": .init(name: NamePath(.chain("declarator"))),
            "declaration": .init(
                name: NamePath(.chain("declarator")),
                requiredFields: ["declarator"],
                ignoredInside: [
                    "function_definition": "A local is not a member; its writes and calls are read instead."
                ]
            ),
            "union_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "field_declaration_list"]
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
            "function_declarator": "Part of a declarator chain, reached through the definition it names.",
            "preproc_def": "A macro is expanded by the preprocessor and is no declaration of the language.",
            "preproc_ifdef": "Wraps the declarations it guards, which are classified on their own.",
            "preproc_if": "Wraps the declarations it guards, which are classified on their own.",
            "preproc_else": "Wraps the declarations it guards, which are classified on their own.",
            "variadic_parameter": "A parameter belongs to its function's signature.",
            "parenthesized_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "abstract_pointer_declarator": "Part of a type with no name to declare."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "argument_list", "assignment_expression", "binary_expression", "bitfield_clause",
            "break_statement", "call_expression", "case_statement", "cast_expression", "comment",
            "compound_statement", "conditional_expression", "do_statement", "else_clause",
            "enumerator_list", "escape_sequence", "expression_statement", "field_declaration_list",
            "field_expression", "field_identifier", "for_statement", "goto_statement", "identifier",
            "if_statement", "initializer_list", "labeled_statement", "null", "number_literal",
            "parameter_list", "parenthesized_expression", "pointer_expression", "preproc_arg",
            "preproc_defined", "primitive_type", "return_statement", "sized_type_specifier",
            "sizeof_expression", "statement_identifier", "storage_class_specifier", "string_content",
            "string_literal", "subscript_expression", "switch_statement", "translation_unit",
            "type_descriptor", "type_identifier", "type_qualifier", "update_expression", "while_statement"
        ]
    }
}
