struct KotlinNodeKinds {

    var inventory: NodeKindInventory {
        NodeKindInventory(extracted: extracted, ignored: ignored, notDeclarations: notDeclarations)
    }

    private var extracted: [String: ExtractedKind] {
        [
            "class_declaration": .init(name: NamePath(.kind("type_identifier"))),
            "companion_object": .init(name: NamePath(synthesizedName: "Companion")),
            "enum_entry": .init(name: NamePath(.kind("simple_identifier"))),
            "secondary_constructor": .init(name: NamePath(synthesizedName: "init")),
            "function_declaration": .init(
                name: NamePath(.kind("simple_identifier")),
                ignoredInside: ["function_declaration": "A local function is not a member of the enclosing type."]
            ),
            "property_declaration": .init(
                name: NamePath(.kind("variable_declaration"), .kind("simple_identifier")),
                ignoredInside: [
                    "function_declaration": "A local binding is not a member; its calls are read instead.",
                    "property_declaration": "A binding inside an accessor body is a local."
                ]
            ),
            // Promoted to a property only when written `val`/`var`, which marks a `binding_pattern_kind`.
            "class_parameter": .init(
                name: NamePath(.kind("simple_identifier")),
                requiredChildren: ["binding_pattern_kind"],
                knownIssue: "KotlinExtractor promotes it to a property but builds the member with no "
                    + "`location`, so nothing ties the declaration back to its line"
            ),
            "object_declaration": .init(name: NamePath(.kind("type_identifier"))),
            "type_alias": .init(name: NamePath(.kind("type_identifier")))
        ]
    }

    private var ignored: [String: String] {
        [
            "package_header": "Sets the artifact's namespace; it declares no type of its own.",
            "primary_constructor": "Carries no name of its own — its `val`/`var` parameters are the "
                + "declarations, and each is checked as a `class_parameter`.",
            "parameter": "A parameter belongs to its member's signature, not to the type's members.",
            "type_parameter": "A generic parameter belongs to its declaration's signature.",
            "variable_declaration": "A property's name site, reached through its `property_declaration`; "
                + "inside a function body it names a local.",
            "import_header": "Module attribution works from file paths, so imports are read for nothing.",
            "anonymous_initializer": "An `init` block is part of the primary constructor, which carries its calls.",
            "getter": "An accessor belongs to its property, which is classified on its own.",
            "setter": "An accessor belongs to its property, which is classified on its own.",
            "lambda_parameters": "A lambda's parameters are locals of its body.",
            "parameter_with_optional_type": "A setter's parameter belongs to its accessor."
        ]
    }

    private var notDeclarations: Set<String> {
        [
            "additive_expression", "annotated_lambda", "annotation", "assignment", "binding_pattern_kind",
            "boolean_literal", "call_expression", "call_suffix", "catch_block", "class_body",
            "class_modifier", "comparison_expression", "constructor_invocation", "control_structure_body",
            "delegation_specifier", "directly_assignable_expression", "do_while_statement",
            "enum_class_body", "finally_block", "for_statement", "function_body", "function_modifier",
            "function_type", "function_type_parameters", "function_value_parameters", "identifier",
            "if_expression", "import_list", "infix_expression", "inheritance_modifier", "integer_literal",
            "interpolated_expression", "interpolated_identifier", "jump_expression", "lambda_literal",
            "long_literal", "member_modifier", "modifiers", "multiline_comment", "navigation_expression",
            "navigation_suffix", "nullable_type", "parameter_modifier", "parameter_modifiers",
            "parenthesized_type", "postfix_expression", "property_delegate", "property_modifier",
            "real_literal", "reification_modifier", "simple_identifier", "source_file", "statements",
            "string_content", "string_literal", "this_expression", "try_expression", "type_arguments",
            "type_constraint", "type_constraints", "type_identifier", "type_parameter_modifiers",
            "type_parameters", "type_projection", "user_type", "value_argument", "value_arguments",
            "variance_modifier", "visibility_modifier", "when_condition", "when_entry", "when_expression",
            "when_subject", "while_statement"
        ]
    }
}
