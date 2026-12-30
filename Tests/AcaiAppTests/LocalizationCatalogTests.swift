import Foundation
import Testing
@testable import AcaiApp
import AcaiTestSupport

/// The app ships in English, German and French, and only Xcode compiles a `Localizable.xcstrings` —
/// so a missing identifier or a missing translation is invisible under `swift build` and surfaces
/// as raw text in a shipped build. These checks read the sources and both catalogs directly, which
/// is why they hold regardless of whether a catalog was compiled.
@Suite("Localization catalog", .timeLimit(.minutes(1)))
struct LocalizationCatalogTests {

    private static let shippedLanguages = ["en", "de", "fr"]

    /// A module with a String Catalog of its own, and the helper whose identifiers it resolves.
    private struct Module {
        let helper: String
        let sourceRoot: URL
    }

    private static let modules = [("app", "AcaiApp"), ("appModel", "AcaiAppModel")].map { helper, directory in
        Module(helper: helper, sourceRoot: RepositoryPaths().root.appendingPathComponent("Sources/\(directory)"))
    }

    /// Every Swift file of the modules, parsed once for the whole suite and keyed by file name.
    private static let scans: [String: [LocalizationSourceScan]] = {
        let files = modules.flatMap { module in
            let walker = FileManager.default.enumerator(at: module.sourceRoot, includingPropertiesForKeys: nil)
            return walker?.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        }
        return files.reduce(into: [:]) { scans, file in
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { return }
            scans[file.lastPathComponent, default: []].append(LocalizationSourceScan(source: source))
        }
    }()

    /// One `.app("Identifier \(x)")` or `.appModel(…)` call site, with the source text of each interpolation.
    private struct Usage {
        let helper: String
        let identifier: String
        let arguments: [String]
        let file: String

        var argumentCount: Int { arguments.count }
    }

    // MARK: - Tests

    @Test("Every identifier exists in the catalog its helper reads")
    func everyIdentifierIsInTheCatalog() throws {
        let catalogs = try catalogsByHelper()
        for usage in usages() {
            let strings = try #require(catalogs[usage.helper])
            let matches = strings.keys.filter {
                $0 == usage.identifier || $0.hasPrefix(usage.identifier + " %")
            }
            #expect(
                matches.count == 1,
                "\(usage.file): '\(usage.identifier)' matches \(matches.count) catalog keys, expected 1"
            )
        }
    }

    @Test("A call site passes exactly as many arguments as its catalog key has placeholders")
    func argumentCountsMatchPlaceholders() throws {
        let strings = try catalogStrings()
        for usage in usages() {
            let key = strings.keys.first { $0 == usage.identifier || $0.hasPrefix(usage.identifier + " %") }
            guard let key else { continue }
            let placeholders = FormatArguments(key).byPosition.count
            #expect(
                placeholders == usage.argumentCount,
                """
                \(usage.file): '\(usage.identifier)' passes \(usage.argumentCount) arguments, \
                catalog key expects \(placeholders)
                """
            )
        }
    }

    @Test("Every localization formats its arguments exactly as the key declares them")
    func specifiersMatchTheKey() throws {
        let strings = try catalogStrings()
        for (key, entry) in strings {
            let declared = FormatArguments(key)
            guard !declared.byPosition.isEmpty else { continue }
            for language in Self.shippedLanguages {
                for format in formats(of: entry, language) {
                    let actual = FormatArguments(format.value, substitutions: format.substitutions)
                    #expect(
                        actual == declared,
                        """
                        \(language) '\(key)': value '\(format.value)' formats \(actual), \
                        the key declares \(declared)
                        """
                    )
                    #expect(
                        actual.strayPercents == 0,
                        """
                        \(language) '\(key)': value '\(format.value)' has a bare % — the formatter \
                        swallows it, so a literal percent sign must be written %%
                        """
                    )
                }
            }
        }
    }

    /// The key a call site looks up is built from the *type* it interpolates — an `Int` renders
    /// `%lld`, so a key written `%@` is never found and the identifier reaches the screen raw. Only
    /// the arguments source text alone proves to be integers are checked here; the rest is on the
    /// Xcode build, which is the only thing that compiles the catalog.
    @Test("An integer argument reaches a catalog key that formats integers")
    func integerArgumentsUseIntegerSpecifiers() throws {
        let strings = try catalogStrings()
        for usage in usages() {
            let key = strings.keys.first { $0 == usage.identifier || $0.hasPrefix(usage.identifier + " %") }
            guard let key else { continue }
            let declared = FormatArguments(key).byPosition
            for (offset, argument) in usage.arguments.enumerated() where isInteger(argument) {
                let specifier = declared[offset + 1]
                #expect(
                    specifier == "lld" || specifier == "d",
                    """
                    \(usage.file): '\(usage.identifier)' passes the integer '\(argument)', \
                    but '\(key)' formats argument \(offset + 1) as %\(specifier ?? "")
                    """
                )
            }
        }
    }

    /// Whether an interpolation is an integer on its source text alone — no type inference.
    private func isInteger(_ argument: String) -> Bool {
        argument.wholeMatch(of: /-?\d+/) != nil
            || argument.hasSuffix(".count")
            || argument.hasPrefix("Int(")
            || argument.contains(/\?\?\s*-?\d+$/)
    }

    /// `Text(someString)` renders whatever it is handed and reads the same whether the string is
    /// chrome that should have been translated or content that must not be. Spelling the intent out
    /// — `verbatim:` for content, `localized:`/`.app` for chrome — is what makes the difference
    /// visible to a reader and checkable here.
    @Test("Every Text says whether its content is localized or verbatim")
    func everyTextDeclaresItsIntent() {
        for (file, scans) in Self.scans {
            for argument in scans.flatMap(\.unmarkedTexts) {
                Issue.record(
                    """
                    \(file): Text(\(argument.prefix(40))…) says nothing about its content — use \
                    Text(verbatim:) for content, Text(localized:)/.app for chrome
                    """
                )
            }
        }
    }

    @Test("A Text handed a bare value says nothing about its content")
    func anUnmarkedTextIsReported() {
        let scan = LocalizationSourceScan(
            source: """
            Text(name)
            Text(verbatim: name)
            Text(.app("View.Sample.Title"))
            Text(date, format: .dateTime)
            """
        )
        #expect(scan.unmarkedTexts == ["name"])
    }

    @Test("No catalog entry is orphaned")
    func noOrphanedEntries() throws {
        let usages = usages()
        for (helper, strings) in try catalogsByHelper() {
            let used = Set(usages.filter { $0.helper == helper }.map(\.identifier))
            for key in strings.keys {
                let identifier = key.prefix { $0 != " " }
                #expect(used.contains(String(identifier)), "'\(key)' is in the .\(helper) catalog but nothing uses it")
            }
        }
    }

    @Test("Every entry is translated into every shipped language")
    func everyEntryIsTranslated() throws {
        for (key, entry) in try catalogStrings() {
            let present = languages(in: entry)
            let missing = Set(Self.shippedLanguages).subtracting(present).sorted()
            #expect(missing.isEmpty, "'\(key)' is missing \(missing.joined(separator: ", "))")
        }
    }

    /// One English string must not come out two different ways in the same language — the reader
    /// sees the same control named differently on two screens.
    @Test("A term is translated the same way everywhere", arguments: ["de", "fr"])
    func translationsAreConsistent(_ language: String) throws {
        var byEnglish: [String: [String: [String]]] = [:]
        for (key, entry) in try catalogStrings() {
            guard let english = text(of: entry, "en"), let translated = text(of: entry, language) else { continue }
            byEnglish[english, default: [:]][translated, default: []].append(key)
        }
        for (english, renderings) in byEnglish where renderings.count > 1 {
            let detail = renderings
                .sorted { $0.key < $1.key }
                .map { "\"\($0.key)\" (\($0.value.sorted().joined(separator: ", ")))" }
                .joined(separator: " vs ")
            Issue.record("\(language): \"\(english)\" is translated \(renderings.count) ways — \(detail)")
        }
    }

    /// The diagram kinds are one family: translating some names and leaving others in English reads
    /// as an oversight. A name may stay English only as a deliberate loanword, listed here.
    private static let loanwordDiagramNames: [String: Set<String>] = [
        "de": ["DiagramType.Hotspots"],
        "fr": []
    ]

    @Test("Diagram names are translated as one family", arguments: ["de", "fr"])
    func diagramNamesAgree(_ language: String) throws {
        let strings = try catalogStrings()
        let loanwords = Self.loanwordDiagramNames[language] ?? []
        let names = strings.keys.filter { $0.hasPrefix("DiagramType.") }
        var untranslated: [String] = []
        var translated: [String] = []
        for key in names.sorted() {
            guard let entry = strings[key], let english = text(of: entry, "en"),
                  let localized = text(of: entry, language) else { continue }
            guard !loanwords.contains(key) else { continue }
            if localized == english { untranslated.append(key) } else { translated.append(key) }
        }
        #expect(
            untranslated.isEmpty || translated.isEmpty,
            """
            \(language): \(translated.count) diagram names are translated but \
            \(untranslated.joined(separator: ", ")) stayed English — translate them too, or add \
            them to `loanwordDiagramNames` if that is deliberate
            """
        )
    }

    @Test("The English title of a node kind, catalog group or coupling zone is its stable English name")
    func titlesMatchTheirEnglishNames() throws {
        let strings = try catalogStrings()
        let named = FreeformDiagramNodeKind.allCases.map { ($0.title, $0.displayName) }
            + FreeformDiagramNodeKind.CatalogGroup.allCases.map { ($0.title, $0.rawValue) }
            + ModuleCouplingChartData.Zone.allCases.map { ($0.title, $0.rawValue) }
        for (title, name) in named {
            #expect(strings[title.key].flatMap { text(of: $0, "en") } == name)
        }
    }

}

// MARK: - Catalog and Source Reading

extension LocalizationCatalogTests {

    // MARK: - Catalog

    private func catalogsByHelper() throws -> [String: [String: [String: Any]]] {
        try Self.modules.reduce(into: [:]) { catalogs, module in
            let url = module.sourceRoot.appendingPathComponent("Resources/Localizable.xcstrings")
            let object = try JSONSerialization.jsonObject(with: try Data(contentsOf: url))
            let catalog = try #require(object as? [String: Any])
            catalogs[module.helper] = try #require(catalog["strings"] as? [String: [String: Any]])
        }
    }

    /// Both catalogs as one, for the rules that hold across them; no identifier may be in both.
    private func catalogStrings() throws -> [String: [String: Any]] {
        try catalogsByHelper().values.reduce(into: [:]) { merged, strings in
            let shared = Set(merged.keys).intersection(strings.keys)
            try #require(shared.isEmpty, "\(shared.sorted().joined(separator: ", ")) are in both catalogs")
            merged.merge(strings) { first, _ in first }
        }
    }

    private func languages(in entry: [String: Any]) -> Set<String> {
        Set((entry["localizations"] as? [String: Any])?.keys ?? [:].keys)
    }

    /// The entry's text in one language: either its flat value, or a plural's `other` form.
    private func text(of entry: [String: Any], _ language: String) -> String? {
        guard let localizations = entry["localizations"] as? [String: Any],
              let localization = localizations[language] as? [String: Any] else { return nil }
        if let unit = localization["stringUnit"] as? [String: Any] { return unit["value"] as? String }
        guard let variations = localization["variations"] as? [String: Any],
              let plural = variations["plural"] as? [String: Any],
              let other = plural["other"] as? [String: Any],
              let unit = other["stringUnit"] as? [String: Any] else { return nil }
        return unit["value"] as? String
    }

    /// One concrete format string of a localization, with the substitutions that resolve its
    /// `%#@name@` tokens. A plural entry has one per plural form; every form has to agree.
    private struct LocalizedFormat {
        let value: String
        let substitutions: [String: [String: Any]]
    }

    /// Every format string a localization can produce — its flat value, or one per plural form.
    private func formats(of entry: [String: Any], _ language: String) -> [LocalizedFormat] {
        guard let localizations = entry["localizations"] as? [String: Any],
              let localization = localizations[language] as? [String: Any] else { return [] }
        let substitutions = localization["substitutions"] as? [String: [String: Any]] ?? [:]
        if let unit = localization["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            return [LocalizedFormat(value: value, substitutions: substitutions)]
        }
        guard let variations = localization["variations"] as? [String: Any],
              let plural = variations["plural"] as? [String: Any] else { return [] }
        return plural.values.compactMap { form in
            guard let form = form as? [String: Any], let unit = form["stringUnit"] as? [String: Any],
                  let value = unit["value"] as? String else { return nil }
            return LocalizedFormat(value: value, substitutions: substitutions)
        }
    }

    // MARK: - Source

    private func usages() -> [Usage] {
        Self.scans.flatMap { file, scans in
            scans.flatMap(\.appCalls).map {
                Usage(helper: $0.helper, identifier: $0.identifier, arguments: $0.arguments, file: file)
            }
        }
    }

}

// MARK: - Bare Literals

extension LocalizationCatalogTests {

    /// The bare literals the app still carries, keyed by file and listed once per occurrence.
    private static let bareLiteralBaseline: [String: [String]] = [:]

    /// `Text(verbatim:)` literals that are content, each with why it stays as written.
    private static let verbatimContentExceptions: [String: [String: String]] = [
        "ClassDiagramInspector.swift": [" x ": "the separator between a width and a height"],
        "CodebaseGlobalsSection.swift": ["k": "the sigil marking a constant, beside = for a variable"],
        "CompareGitOverlay.swift": ["HEAD": "the git ref, spelled the same in every language"],
        "NewCodebaseSheet+Remote.swift": [
            "https://example.com/team/project.git": "a sample address in a field prompt"
        ]
    ]

    @Test("No string reaches the interface as a bare literal")
    func noBareLiterals() {
        let audit = BareLiteralAudit(
            baseline: Self.bareLiteralBaseline,
            verbatimExceptions: Self.verbatimContentExceptions,
            scans: Self.scans
        )
        #expect(
            audit.unexpected.isEmpty,
            """
            \(audit.unexpected.joined(separator: ", ")) reach the interface as bare literals — \
            pass .app("…") for chrome, or interpolate the content into Text(verbatim:)
            """
        )
        #expect(
            audit.settled.isEmpty,
            "\(audit.settled.joined(separator: ", ")) no longer occur — drop them from `bareLiteralBaseline`"
        )
        #expect(
            audit.staleExceptions.isEmpty,
            """
            \(audit.staleExceptions.joined(separator: ", ")) no longer occur — drop them from \
            `verbatimContentExceptions`
            """
        )
    }

    @Test("Both branches of a ternary in a localizable position are bare literals")
    func aTernaryLiteralIsABareLiteral() {
        let scan = LocalizationSourceScan(
            source: #"""
            Text(isOn ? "On" : "Off")
            Text(c ? name ?? "Untitled" : "Off")
            Text("x" == mode ? "Yes" : "No")
            Text(c ? ("Open") : (d ? "Shut" : "Ajar"))
            """#
        )
        #expect(scan.chromeLiterals == ["On", "Off", "Untitled", "Off", "Yes", "No", "Open", "Shut", "Ajar"])
    }

    @Test("A literal behind a coalesce in a localizable position is a bare literal")
    func aCoalescedLiteralIsABareLiteral() {
        let scan = LocalizationSourceScan(
            source: #"""
            .navigationTitle(diagram?.name ?? "Freeform Diagram")
            .help(name ?? (c ? "Hidden" : "Shown"))
            """#
        )
        #expect(scan.chromeLiterals.sorted() == ["Freeform Diagram", "Hidden", "Shown"])
    }

    @Test("A literal in a ternary inside Text(verbatim:) is a bare literal")
    func aTernaryVerbatimLiteralIsABareLiteral() {
        let scan = LocalizationSourceScan(
            source: #"""
            Text(verbatim: one ? "Self-Transition" : "Transition")
            Text(verbatim: "\(count) \(count == 1 ? "item" : "items")")
            """#
        )
        #expect(scan.verbatimLiterals == ["Self-Transition", "Transition", "item", "items"])
    }

    @Test("A letter outside interpolation in Text(verbatim:) is a bare literal, however the call is broken")
    func aVerbatimLetterIsABareLiteral() {
        let scan = LocalizationSourceScan(
            source: #"""
            Text(verbatim: "Size \(width) kB")
            Text(
                verbatim: "English"
            )
            Text(verbatim: "\(xs.joined(separator: " (")) items")
            """#
        )
        #expect(scan.verbatimLiterals == ["Size  kB", "English", " items"])
    }

    @Test("The name of a chart value is a bare literal")
    func aChartValueNameIsABareLiteral() {
        let scan = LocalizationSourceScan(
            source: #"""
            PointMark(x: .value("Churn", file.churn), y: .value(Text(.app("View.Sample.Axis")), file.complexity))
            """#
        )
        #expect(scan.chromeLiterals == ["Churn"])
    }

    @Test("Interpolated content, a catalog identifier and an unlabelled control are not bare")
    func contentAndIdentifiersAreNotBareLiterals() {
        let scan = LocalizationSourceScan(
            source: #"""
            Text(verbatim: "\(count) → \(total)")
            Text(verbatim: "\(xs.joined(separator: ")) or "))")
            Text(.app("View.Sample.Title"))
            Picker("", selection: $choice) { }
            // Text("Commented out")
            """#
        )
        #expect(scan.chromeLiterals.isEmpty)
        #expect(scan.verbatimLiterals.isEmpty)
    }

    @Test("A new occurrence of an accepted bare literal is reported")
    func aRepeatedBaselineLiteralIsUnexpected() {
        let audit = BareLiteralAudit(
            baseline: ["Sample.swift": ["Method", "Method"]],
            verbatimExceptions: [:],
            scans: ["Sample.swift": [LocalizationSourceScan(source: #"Text(a ? "Method" : b ? "Method" : "Method")"#)]]
        )
        #expect(audit.unexpected == [#"Sample.swift: "Method""#])
        #expect(audit.settled.isEmpty)
    }

    @Test("A baseline entry or a verbatim exception that no longer occurs is reported")
    func aStaleEntryIsReported() {
        let audit = BareLiteralAudit(
            baseline: ["Sample.swift": ["Method", "Function"]],
            verbatimExceptions: ["Sample.swift": ["HEAD": "a git ref", "kB": "a unit"]],
            scans: [
                "Sample.swift": [LocalizationSourceScan(source: #"Text(c ? "Method" : name); Text(verbatim: "HEAD")"#)]
            ]
        )
        #expect(audit.unexpected.isEmpty)
        #expect(audit.settled == [#"Sample.swift: "Function""#])
        #expect(audit.staleExceptions == [#"Sample.swift: "kB""#])
    }
}
