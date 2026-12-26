struct TypeScriptNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(extracted: extracted, ignored: ignored, notDeclarations: notDeclarations)
    }

    private let unlocated = "JSExtractor records it with no `location`, so nothing ties it back to its line"

    private var extracted: [String: ExtractedKind] {
        [
            "class_declaration": .init(name: NamePath(.field("name"))),
            "abstract_class_declaration": .init(name: NamePath(.field("name"))),
            "interface_declaration": .init(name: NamePath(.field("name"))),
            "type_alias_declaration": .init(name: NamePath(.field("name"))),
            "enum_declaration": .init(name: NamePath(.field("name"))),
            "method_definition": .init(
                name: NamePath(.field("name")),
                knownIssueInside: ["public_field_definition": "A class expression held by a field is dropped"]
            ),
            "method_signature": .init(name: NamePath(.field("name"))),
            "abstract_method_signature": .init(name: NamePath(.field("name"))),
            "public_field_definition": .init(
                name: NamePath(.field("name")),
                knownIssueInside: ["public_field_definition": "A class expression held by a field is dropped"]
            ),
            "function_declaration": .init(name: NamePath(.field("name"))),
            "enum_assignment": .init(
                name: NamePath(.field("name")),
                knownIssue: "JSExtractor builds the `EnumCase` with no `location`, so nothing ties the "
                    + "case back to its line"
            ),
            "property_signature": .init(
                name: NamePath(.field("name")),
                ignoredInside: ["required_parameter": "An inline object type belongs to its member's signature."],
                knownIssueInside: [
                    "type_alias_declaration": "A type alias keeps only its name — the object type's "
                        + "properties are never extracted"
                ]
            ),
            "required_parameter": .init(
                name: NamePath(.field("pattern")),
                requiredChildren: ["accessibility_modifier"]
            ),
            "variable_declarator": .init(
                name: NamePath(.field("name")),
                ignoredInside: [
                    "function_declaration": "A local binding is not a declaration; its calls are read instead.",
                    "method_definition": "A local binding is not a declaration; its calls are read instead."
                ]
            ),
            "call_signature": .init(name: NamePath(synthesizedName: "call"), knownIssue: unlocated),
            "construct_signature": .init(name: NamePath(synthesizedName: "new"), knownIssue: unlocated),
            "internal_module": .init(name: NamePath(.field("name")), knownIssue: unlocated),
            "module": .init(name: NamePath(.field("name")), knownIssue: unlocated)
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
            "type_parameter": "A generic parameter belongs to its declaration's signature.",
            "pair": "An object literal's entry is a value, not a declared member.",
            "shorthand_property_identifier_pattern": "A destructuring binding names a local.",
            "object_assignment_pattern": "A destructuring binding with a default names a local.",
            "class": "An unnamed class expression; the binding or field that holds it carries the name.",
            "ambient_declaration": "Wraps the declaration it makes ambient, which is classified on its own.",
            "index_signature": "A computed key has no name to declare.",
            "optional_parameter": "A parameter belongs to its member's signature.",
            "shorthand_property_identifier": "An object literal's entry is a value, not a declared member."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "accessibility_modifier", "arguments", "array", "array_pattern", "array_type", "arrow_function",
            "assignment_expression", "augmented_assignment_expression", "await_expression",
            "binary_expression", "break_statement", "call_expression", "catch_clause", "class_body",
            "class_heritage", "comment", "conditional_type", "constraint", "decorator", "default_type",
            "do_statement", "else_clause", "enum_body", "expression_statement", "extends_clause",
            "extends_type_clause", "false", "finally_clause", "for_in_statement", "for_statement",
            "formal_parameters", "function_type", "generic_type", "identifier", "if_statement",
            "implements_clause", "index_type_query", "infer_type", "interface_body", "jsx_attribute",
            "jsx_closing_element", "jsx_element", "jsx_expression", "jsx_opening_element",
            "jsx_self_closing_element", "jsx_text", "literal_type", "lookup_type", "mapped_type_clause",
            "member_expression", "nested_type_identifier", "new_expression", "null", "number", "object",
            "object_pattern", "object_type", "opting_type_annotation", "optional_chain",
            "override_modifier", "parenthesized_expression", "predefined_type",
            "private_property_identifier", "program", "property_identifier", "rest_pattern",
            "return_statement", "spread_element", "statement_block", "string", "string_fragment", "super",
            "switch_body", "switch_case", "switch_default", "switch_statement", "template_string",
            "template_substitution", "ternary_expression", "this", "this_type", "throw_statement", "true",
            "try_statement", "tuple_type", "type_annotation", "type_arguments", "type_assertion",
            "type_identifier", "type_parameters", "type_predicate", "type_predicate_annotation",
            "unary_expression", "undefined", "union_type", "update_expression", "while_statement"
        ]
    }
}
