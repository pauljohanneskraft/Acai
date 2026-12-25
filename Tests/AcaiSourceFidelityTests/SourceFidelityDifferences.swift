import AcaiCore
import AcaiLibrary

/// What each language may differ on, and why; a parser that loses information belongs in `KnownParserIssues`.
struct SourceFidelityDifferences {
    let byLanguage: [CodeArtifact.SourceLanguage: DeclaredLanguageDifference] = [
        .swift: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .sugaredGenericCollections(array: "Array", dictionary: "Dictionary"),
                reason: "`Array<T>` is written `[T]`, `Dictionary<K, V>` `[K: V]`"
            )
        ]),
        .kotlin: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .substitutedName(suffix: "Companion", keyword: "companion"),
                reason: "an unnamed `companion object` is reported under Kotlin's own default name"
            ),
            .init(
                kind: .substitutedName(suffix: "init", keyword: "constructor"),
                reason: "a `constructor` is reported as `init`, the name the JVM parsers share"
            ),
            .init(
                kind: .substitutedName(suffix: "init", keyword: "class"),
                reason: "a primary constructor may omit `constructor`, so its `init` sits on the `class` header"
            )
        ]),
        .java: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .substitutedName(suffix: "init", keyword: "static"),
                reason: "a `static { … }` block has no name, so it is reported as `init`"
            )
        ]),
        .dart: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .substitutedName(suffix: "Extension", keyword: "extension"),
                reason: "an unnamed `extension on T` is reported as `TExtension`"
            ),
            .init(
                kind: .fieldTypeForwardedToConstructorParameter,
                reason: "a `this.x` formal takes its type from the field it initializes"
            )
        ]),
        .python: DeclaredLanguageDifference(allowances: [
            .init(kind: .genericArgumentBrackets(open: "[", close: "]"), reason: "generics are subscripts: `List[T]`"),
            .init(
                kind: .optionalSpelling(prefix: "Optional[", suffix: "]"),
                reason: "`Optional[T]` is reported as an optional `T`"
            ),
            .init(kind: .optionalSpelling(prefix: "", suffix: "|None"), reason: "`T | None` is an optional `T`"),
            .init(
                kind: .unionSpelling(open: "Union[", separator: ",", close: "]"),
                reason: "`Union[A, B]` is reported as `A` with `B` as its argument"
            ),
            .init(
                kind: .unionSpelling(open: "", separator: "|", close: ""),
                reason: "`A | B` is reported as `A` with `B` as its argument"
            ),
            .init(
                kind: .referenceWrapper(prefix: "\"", suffix: "\""),
                reason: "a forward reference is quoted: `\"Engine\"`"
            )
        ]),
        .typeScript: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .optionalSpelling(prefix: "?:", suffix: ""),
                reason: "an optional property or parameter carries its `?` on the name, before the annotation"
            )
        ]),
        .cpp: DeclaredLanguageDifference(allowances: [
            .init(
                kind: .unmodelledTypeSuffix("&"),
                reason: "reference declarators are stripped, so a reference carries the referent's type"
            ),
            .init(
                kind: .optionalSpelling(prefix: "std::optional<", suffix: ">"),
                reason: "`std::optional<T>` is reported as an optional `T`"
            )
        ])
    ]

    func difference(for language: CodeArtifact.SourceLanguage) -> DeclaredLanguageDifference {
        byLanguage[language] ?? DeclaredLanguageDifference()
    }
}
