import AcaiCore

/// Wrong values the goldens pin because a parser gets them wrong; fixing one fails its entry until it is removed.
struct KnownGoldenDefects {

    struct Entry: Sendable, CustomStringConvertible {
        let fileName: String
        let defect: String
        let issue: Int
        let isFixed: @Sendable (CodeArtifact) throws -> Bool

        var description: String { "\(fileName): \(defect)" }
    }

    struct MissingDeclaration: Error {
        let name: String
    }

    let entries = swift + java + kotlin + javaScript + cFamily

    private static let swift: [Entry] = [
        .init(fileName: "Members.swift", defect: "a setter's writes are dropped", issue: 668) {
            try $0.member("available", of: "Ledger").writes("balance")
        },
        .init(fileName: "Members.swift", defect: "a read of a property without a written type is dropped", issue: 668) {
            try $0.member("deposit", of: "Ledger").reads("journal")
        },
        .init(fileName: "Members.swift", defect: "a closure parameter named like a method counts as a call", issue: 668) {
            try !$0.member("settle", of: "Ledger").callSites.contains { $0.methodName == "total" }
        },
        .init(fileName: "Members.swift", defect: "a subscript parameter gets an argument label", issue: 668) {
            try $0.member("subscript", of: "Ledger").parameter("index").externalName == nil
        }
    ]

    private static let java: [Entry] = [
        .init(fileName: "Members.java", defect: "a varargs parameter loses its type", issue: 669) {
            try $0.member("settle", of: "Ledger").parameter("reasons").type?.name == "String"
        },
        .init(fileName: "Members.java", defect: "a static block's writes are dropped", issue: 669) {
            try $0.member("init", of: "Ledger").writes("opened")
        },
        .init(fileName: "Edges.java", defect: "`sealed` is dropped", issue: 669) {
            try $0.type("Shape").modifiers.contains(.sealed)
        }
    ]

    private static let kotlin: [Entry] = [
        .init(fileName: "members.kt", defect: "a `vararg` parameter is not variadic", issue: 670) {
            try $0.member("settle", of: "Ledger").parameter("reasons").isVariadic
        },
        .init(fileName: "members.kt", defect: "an `init` block's writes are dropped", issue: 670) {
            try $0.type("Ledger").members.contains {
                $0.kind == .initializer && $0.parameters.isEmpty && $0.writes("balance")
            }
        }
    ]

    private static let javaScript: [Entry] = [
        .init(fileName: "edges.js", defect: "a bound class expression's supertype edge names no type", issue: 671) {
            _ = try $0.type("Leaf")
            return $0.relationships.contains { $0.source == "Leaf" && $0.target == "Tree" }
        },
        .init(fileName: "edges.js", defect: "a static block's writes are dropped", issue: 671) {
            try $0.type("Tree").members.contains { $0.writes("count") }
        },
        .init(fileName: "members.js", defect: "a write to a `#private` field is dropped", issue: 671) {
            try $0.member("deposit", of: "Ledger").writes("#reserve")
        },
        .init(fileName: "members.ts", defect: "a read of a `#private` field is dropped", issue: 671) {
            try $0.member("load", of: "Ledger").reads("#secret")
        },
        .init(fileName: "members.js", defect: "a rest parameter is not variadic", issue: 671) {
            try $0.member("settle", of: "Ledger").onlyParameter().isVariadic
        },
        .init(fileName: "members.ts", defect: "a rest parameter is not variadic", issue: 671) {
            try $0.member("settle", of: "Ledger").onlyParameter().isVariadic
        }
    ]

    private static let cFamily: [Entry] = [
        .init(fileName: "edges.c", defect: "a function-pointer typedef aliases its return type", issue: 672) {
            try $0.type("Compare").inheritedTypes.map(\.name) != ["int"]
        },
        .init(fileName: "edges.c", defect: "a function returning a function pointer loses its parameters", issue: 672) {
            try !$0.function("tree_picker").parameters.isEmpty
        },
        .init(fileName: "edges.c", defect: "a function-pointer parameter becomes its return type", issue: 672) {
            try $0.member("visit", of: "Tree").parameter("callback").type?.name != "void"
        },
        .init(fileName: "members.c", defect: "a trailing `...` is dropped", issue: 672) {
            try $0.function("ledger_settle").parameters.contains(where: \.isVariadic)
        },
        .init(fileName: "members.c", defect: "a file-scope `static` variable is public", issue: 672) {
            try $0.globalVariable("opened").accessLevel == .filePrivate
        },
        .init(fileName: "edges.cpp", defect: "a parameter pack loses its name and type", issue: 672) {
            try $0.function("count").onlyParameter().type != nil
        },
        .init(fileName: "edges.cpp", defect: "a trailing return type is recorded as `auto`", issue: 672) {
            try $0.function("unit").type?.name != "auto"
        }
    ]
}

private extension CodeArtifact {

    func type(_ name: String) throws -> TypeDeclaration {
        try types.first { $0.name == name }.orMissing(name)
    }

    func member(_ name: String, of typeName: String) throws -> Member {
        try type(typeName).members.first { $0.name == name }.orMissing("\(typeName).\(name)")
    }

    func function(_ name: String) throws -> Member {
        try freestandingFunctions.first { $0.name == name }.orMissing(name)
    }

    func globalVariable(_ name: String) throws -> Member {
        try globalVariables.first { $0.name == name }.orMissing(name)
    }
}

private extension Member {

    func writes(_ target: String) -> Bool {
        assignments.contains { $0.targetName == target }
    }

    func reads(_ field: String) -> Bool {
        fieldReads.contains { $0.name == field }
    }

    func parameter(_ name: String) throws -> Parameter {
        try parameters.first { $0.internalName == name }.orMissing("\(self.name)(\(name))")
    }

    func onlyParameter() throws -> Parameter {
        try (parameters.count == 1 ? parameters.first : nil).orMissing("\(name)'s only parameter")
    }
}

private extension Optional {

    func orMissing(_ name: String) throws -> Wrapped {
        guard let self else { throw KnownGoldenDefects.MissingDeclaration(name: name) }
        return self
    }
}
