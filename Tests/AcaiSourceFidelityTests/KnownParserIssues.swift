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

    let entries = Self.unlocated + Self.misspelled

    func entries(for subject: SourceFidelityCorpus.Subject) -> [Entry] {
        entries.filter { $0.subject == subject.label }
    }

    private static let unlocated: [Entry] = [
        ("golden/shop.kt", ["member Item.name", "member Money.amount", "member Money.currency", "member Product.base"],
         unlocatedKotlinConstructorProperty),
        ("golden/edges.kt", ["member Tracked.label"], unlocatedKotlinConstructorProperty),
        ("golden/release.kts", ["member Target.name", "member Target.archive"], unlocatedKotlinConstructorProperty),
        ("golden/shop.ts", ["case Category.Food", "case Category.Tool"], unlocatedTypeScriptEnumCase),
        ("contract/enum-cases/typescript.ts", ["case Genre.pop", "case Genre.rock"], unlocatedTypeScriptEnumCase),
        ("contract/enum-raw-value/typescript.ts", ["case Genre.pop"], unlocatedTypeScriptEnumCase),
        ("golden/edges.ts", ["case Direction.Up", "case Direction.Down"], unlocatedTypeScriptEnumCase),
        ("golden/edges.ts", ["member Visitor.call", "member Visitor.new"],
         "Unfiled: the TypeScript parser gives a call or construct signature no location"),
        ("golden/edges.ts", ["type Graph", "type Graph.Layout", "type \"remote\""],
         "Unfiled: the TypeScript parser gives a namespace or module no location"),
        ("golden/shop.js", ["type Legacy", "member Legacy.describe"],
         "Unfiled: the JavaScript parser gives a prototype-built type and its methods no location")
    ].flatMap { subject, declarations, issue in
        declarations.map {
            Entry(subject: subject, declaration: $0, rule: .location, detail: "has no location", issue: issue)
        }
    }

    private static let misspelled: [Entry] = [
        ("golden/Edges.java", "member Visitor.visitAll", "'List<? extends Tree<?><Tree<?>>>'", doubledWildcardBound),
        ("golden/Edges.java", "member Tree.accept", "'Visitor<? super R<R>>'", doubledWildcardBound),
        ("golden/Edges.java", "member Tree.accept", "'Function<T,? extends R<R>>'", doubledWildcardBound),
        ("golden/Edges.swift", "member Tree.pair", "'(Value, Value)<Value,Value?>'",
         "Unfiled: the Swift parser names a tuple by its elements and repeats them as generic arguments"),
        ("golden/Edges.swift", "member Tree.transform", "'(Value) -> Tree'",
         "Unfiled: the Swift parser drops a function type's `throws` and its result's generic arguments"),
        ("golden/edges.cpp", "member Tree.visit", "'std::function<void>'",
         "Unfiled: the C++ parser drops the parameter list of a function type used as a template argument"),
        ("golden/edges.kt", "member Tree.transform", "'(T, Int) -> Tree<T>?'",
         "Unfiled: the Kotlin parser drops the parentheses that make a function type nullable"),
        ("golden/edges.kt", "member Listener.changed", "'Tree' is followed by '<'", droppedStarProjection),
        ("golden/edges.kt", "member Leaf.changed", "'Tree' is followed by '<'", droppedStarProjection)
    ].map { subject, declaration, detail, issue in
        Entry(subject: subject, declaration: declaration, rule: .type, detail: detail, issue: issue)
    }

    private static let doubledWildcardBound =
        "Unfiled: the Java parser spells a bounded wildcard's bound and repeats it as a generic argument"

    private static let droppedStarProjection =
        "Unfiled: the Kotlin parser drops a star projection"

    private static let unlocatedKotlinConstructorProperty =
        "Unfiled: the Kotlin parser gives a property declared in a primary constructor no location"

    private static let unlocatedTypeScriptEnumCase =
        "Unfiled: the TypeScript parser gives an enum case no location"
}
