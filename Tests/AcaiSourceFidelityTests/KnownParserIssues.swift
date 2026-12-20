/// Violations a parser defect explains; each entry fails the suite on its own once it stops matching.
struct KnownParserIssues {

    struct Entry: Sendable {
        let subject: String
        let declaration: String
        let rule: FidelityViolation.Rule
        /// Enough detail to name the exact reference, so a sibling defect is not swallowed with it.
        let detail: String
        let issue: String

        func matches(_ violation: FidelityViolation) -> Bool {
            violation.rule == rule
                && violation.declaration == declaration
                && violation.detail.contains(detail)
        }
    }

    let entries: [Entry]

    init() {
        let nullability = "#614: the Dart signature readers fold a name's type arguments but not a `?` after them, "
            + "so a nullable parameter type reports isOptional: false"
        let arguments = "The same Dart signature readers drop a parameter type's arguments outright, so `List<T> xs` "
            + "reports `List` with none. Unfiled: #614 covers the `?`, not this, and this suite found it"
        entries = Self.unlocated + [
            Entry(
                subject: "golden/members.dart", declaration: "member Counter.withCallback",
                rule: .type, detail: "parameter 'at'", issue: nullability
            ),
            Entry(
                subject: "golden/types.dart", declaration: "member Matrix.Matrix",
                rule: .type, detail: "parameter 'values'", issue: arguments
            ),
            Entry(
                subject: "golden/types.dart", declaration: "member Matrix.compareTo",
                rule: .type, detail: "parameter 'other'", issue: arguments
            )
        ]
    }

    func entries(for subject: SourceFidelityCorpus.Subject) -> [Entry] {
        entries.filter { $0.subject == subject.label }
    }

    private static let unlocated: [Entry] = [
        ("golden/shop.kt", ["member Item.name", "member Item.init", "member Money.amount", "member Money.currency",
                            "member Money.init", "member Product.base", "member Product.init"],
         "Unfiled: the Kotlin parser gives a primary constructor and the properties it declares no location"),
        ("golden/shop.ts", ["case Category.Food", "case Category.Tool"], unlocatedTypeScriptEnumCase),
        ("contract/enum-cases/typescript.ts", ["case Genre.pop", "case Genre.rock"], unlocatedTypeScriptEnumCase),
        ("contract/enum-raw-value/typescript.ts", ["case Genre.pop"], unlocatedTypeScriptEnumCase),
        ("golden/shop.ts", ["member Product.base"],
         "Unfiled: the TypeScript parser gives a constructor parameter property no location"),
        ("golden/shop.js", ["type Legacy", "member Legacy.describe"],
         "Unfiled: the JavaScript parser gives a prototype-built type and its methods no location")
    ].flatMap { subject, declarations, issue in
        declarations.map {
            Entry(subject: subject, declaration: $0, rule: .location, detail: "has no location", issue: issue)
        }
    }

    private static let unlocatedTypeScriptEnumCase =
        "Unfiled: the TypeScript parser gives an enum case no location"
}
