struct JavaNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(extracted: extracted, ignored: ignored, notDeclarations: notDeclarations)
    }

    private var extracted: [String: ExtractedKind] {
        [
            "class_declaration": .init(name: NamePath(.field("name"))),
            "interface_declaration": .init(name: NamePath(.field("name"))),
            "enum_declaration": .init(name: NamePath(.field("name"))),
            "record_declaration": .init(name: NamePath(.field("name"))),
            "enum_constant": .init(name: NamePath(.field("name"))),
            "constructor_declaration": .init(name: NamePath(.field("name"))),
            "method_declaration": .init(
                name: NamePath(.field("name")),
                ignoredInside: ["method_declaration": "An anonymous class's method belongs to a value, not to a type."]
            ),
            "field_declaration": .init(name: NamePath(.field("declarator"), .field("name"))),
            "annotation_type_declaration": .init(name: NamePath(.field("name"))),
            "annotation_type_element_declaration": .init(name: NamePath(.field("name"))),
            "static_initializer": .init(name: NamePath(synthesizedName: "init"))
        ]
    }

    private var ignored: [String: String] {
        [
            "package_declaration": "Sets the artifact's namespace; it declares no type of its own.",
            "import_declaration": "Module attribution works from file paths, so imports are read for nothing.",
            "local_variable_declaration": "A local is not a member; its writes and calls are read instead.",
            "variable_declarator": "A field's name site, reached through its `field_declaration`; under a "
                + "`local_variable_declaration` it names a local.",
            "formal_parameter": "A parameter belongs to its member's signature, not to the type's members.",
            "type_parameter": "A generic parameter belongs to its declaration's signature.",
            "catch_formal_parameter": "A caught exception is a local of its handler.",
            "spread_parameter": "A parameter belongs to its member's signature, not to the type's members.",
            "lambda_expression": "A lambda is a value; its calls are read as the enclosing member's."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "annotation", "annotation_argument_list", "annotation_type_body", "argument_list",
            "array_initializer", "array_type", "assignment_expression", "binary_expression", "block",
            "block_comment", "boolean_type", "break_statement", "catch_clause", "catch_type", "class_body",
            "constructor_body", "decimal_floating_point_literal", "decimal_integer_literal", "dimensions",
            "do_statement", "enhanced_for_statement", "enum_body", "enum_body_declarations",
            "explicit_constructor_invocation", "expression_statement", "field_access", "finally_clause",
            "floating_point_type", "for_statement", "formal_parameters", "generic_type", "identifier",
            "if_statement", "integral_type", "interface_body", "line_comment", "marker_annotation",
            "method_invocation", "modifiers", "null_literal", "object_creation_expression",
            "parenthesized_expression", "permits", "program", "return_statement", "scoped_identifier",
            "scoped_type_identifier", "string_fragment", "string_literal", "super", "super_interfaces",
            "superclass", "switch_block", "switch_block_statement_group", "switch_expression",
            "switch_label", "ternary_expression", "this", "throw_statement", "throws", "true",
            "try_statement", "type_arguments", "type_bound", "type_identifier", "type_list",
            "type_parameters", "update_expression", "void_type", "while_statement", "wildcard"
        ]
    }
}
