struct JavaScriptNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(extracted: extracted, ignored: ignored, notDeclarations: notDeclarations)
    }

    private var extracted: [String: ExtractedKind] {
        [
            "class_declaration": .init(name: NamePath(.field("name"))),
            "method_definition": .init(
                name: NamePath(.field("name")),
                knownIssueInside: ["public_field_definition": "A class expression held by a field is dropped"]
            ),
            "public_field_definition": .init(
                name: NamePath(.field("name")),
                knownIssueInside: ["public_field_definition": "A class expression held by a field is dropped"]
            ),
            "function_declaration": .init(
                name: NamePath(.field("name")),
                ignoredInside: ["function_declaration": "A local function is not a declaration of the module."]
            ),
            "variable_declarator": .init(
                name: NamePath(.field("name")),
                ignoredInside: [
                    "function_declaration": "A local binding is not a declaration; its calls are read instead.",
                    "method_definition": "A local binding is not a declaration; its calls are read instead."
                ]
            )
        ]
    }

    private var ignored: [String: String] {
        [
            "import_statement": "Module attribution works from file paths, so imports are read for nothing.",
            "import_clause": "Part of an `import_statement`, which is read for nothing.",
            "import_specifier": "Part of an `import_statement`, which is read for nothing.",
            "named_imports": "Part of an `import_statement`, which is read for nothing.",
            "export_statement": "Wraps the declaration it exports, which is classified on its own.",
            "lexical_declaration": "Holds the `variable_declarator`s that carry the names.",
            "function_expression": "An expression; the binding that holds it carries the name.",
            "required_parameter": "A parameter belongs to its member's signature. JavaScript has no "
                + "parameter properties, so none is ever promoted to a member.",
            "pair": "An object literal's entry is a value, not a declared member.",
            "shorthand_property_identifier_pattern": "A destructuring binding names a local.",
            "object_assignment_pattern": "A destructuring binding with a default names a local.",
            "class": "An unnamed class expression; the binding or field that holds it carries the name.",
            "export_specifier": "Names a declaration made elsewhere in the file."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "arguments", "array", "array_pattern", "arrow_function", "assignment_expression",
            "augmented_assignment_expression", "await_expression", "binary_expression", "break_statement",
            "call_expression", "catch_clause", "class_body", "class_heritage", "class_static_block",
            "comment", "computed_property_name", "do_statement", "else_clause", "export_clause",
            "expression_statement", "extends_clause", "false", "finally_clause", "for_in_statement",
            "for_statement", "formal_parameters", "identifier", "if_statement", "jsx_attribute",
            "jsx_closing_element", "jsx_element", "jsx_expression", "jsx_opening_element",
            "jsx_self_closing_element", "jsx_text", "member_expression", "new_expression", "null", "number",
            "object", "object_pattern", "optional_chain", "parenthesized_expression",
            "private_property_identifier", "program", "property_identifier", "rest_pattern",
            "return_statement", "spread_element", "statement_block", "string", "string_fragment", "super",
            "switch_body", "switch_case", "switch_default", "switch_statement", "ternary_expression",
            "this", "throw_statement", "true", "try_statement", "type_identifier", "unary_expression",
            "update_expression", "while_statement", "yield_expression"
        ]
    }
}
