struct CppNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(
            extracted: extracted,
            ignored: ignored,
            notDeclarations: notDeclarations,
            scopeKinds: ["template_declaration"]
        )
    }

    private var extracted: [String: ExtractedKind] {
        [
            // Named without a body is a type reference; a body without a name has no name to find.
            "class_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "field_declaration_list"]
            ),
            "struct_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "field_declaration_list"]
            ),
            "enum_specifier": .init(
                name: NamePath(.field("name")),
                requiredChildren: ["type_identifier", "enumerator_list"]
            ),
            "enumerator": .init(name: NamePath(.field("name"))),
            "field_declaration": .init(name: NamePath(.chain("declarator")), requiredFields: ["declarator"]),
            "function_definition": .init(name: NamePath(.chain("declarator"))),
            "declaration": .init(
                name: NamePath(.chain("declarator")),
                requiredFields: ["declarator"],
                ignoredInside: [
                    "function_definition": "A local is not a member; its writes and calls are read instead."
                ],
                knownIssueInside: ["template_declaration": "A member template declared without a body is dropped"]
            ),
            "alias_declaration": .init(name: NamePath(.field("name"))),
            "type_definition": .init(name: NamePath(.chain("declarator"))),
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
            "namespace_definition": "A namespace qualifies the names declared inside it; it declares no "
                + "type of its own.",
            "template_declaration": "Wraps the declaration it parameterizes, which is classified on its own.",
            "type_parameter_declaration": "A generic parameter belongs to its declaration's signature.",
            "parameter_declaration": "A parameter belongs to its function's signature.",
            "optional_parameter_declaration": "A defaulted parameter belongs to its function's signature.",
            "init_declarator": "A declarator's name site, reached through the `declaration` that holds it.",
            "array_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "pointer_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "function_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "reference_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "preproc_def": "A macro is expanded by the preprocessor and is no declaration of the language.",
            "preproc_ifdef": "Wraps the declarations it guards, which are classified on their own.",
            "friend_declaration": "Grants access to a type declared elsewhere.",
            "using_declaration": "Re-exposes a name declared elsewhere.",
            "field_initializer_list": "Writes existing fields rather than declaring any.",
            "field_initializer": "Writes an existing field rather than declaring one.",
            "lambda_expression": "A lambda is a value; its calls are read as the enclosing member's.",
            "variadic_type_parameter_declaration": "A generic parameter belongs to its declaration's signature.",
            "variadic_parameter_declaration": "A parameter belongs to its function's signature.",
            "variadic_declarator": "A parameter pack's name site, part of its function's signature.",
            "parenthesized_declarator": "Part of a declarator chain, reached through the declaration it names.",
            "abstract_function_declarator": "Part of a type with no name to declare.",
            "abstract_reference_declarator": "Part of a type with no name to declare."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "access_specifier", "argument_list", "assignment_expression", "auto", "base_class_clause",
            "binary_expression", "break_statement", "call_expression", "case_statement", "catch_clause",
            "comment", "compound_statement", "condition_clause", "declaration_list",
            "default_method_clause", "delete_expression", "delete_method_clause", "destructor_name",
            "do_statement", "else_clause", "enumerator_list", "explicit_function_specifier",
            "expression_statement", "false", "field_declaration_list", "field_expression",
            "field_identifier", "for_range_loop", "for_statement", "identifier", "if_statement",
            "initializer_list", "lambda_capture_specifier", "namespace_identifier",
            "nested_namespace_specifier", "new_expression", "noexcept", "null", "number_literal",
            "operator_name", "parameter_list", "parenthesized_expression", "placeholder_type_specifier",
            "pointer_expression", "primitive_type", "qualified_identifier", "return_statement",
            "sized_type_specifier", "sizeof_expression", "storage_class_specifier", "string_content",
            "string_literal", "subscript_argument_list", "subscript_expression", "switch_statement",
            "template_argument_list", "template_parameter_list", "template_type", "this", "throw_statement",
            "trailing_return_type", "translation_unit", "true", "try_statement", "type_descriptor",
            "type_identifier", "type_qualifier", "update_expression", "virtual_specifier", "while_statement"
        ]
    }
}
