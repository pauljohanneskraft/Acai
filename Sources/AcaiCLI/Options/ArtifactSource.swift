import ArgumentParser
import Foundation
import AcaiCore
import AcaiLibrary

/// The shared `--from` / `--source` / `--language` inputs that select the `CodeArtifact` a command
/// operates on, plus the loading and validation logic. `@OptionGroup`-ed into each command.
struct ArtifactSource: ParsableArguments {
    @Option(name: .long, help: "Name of a stored analysis or path to a .json file.")
    var from: String?

    @Option(name: .long, help: "Path to a source directory to analyze on the fly.")
    var source: String?

    @Option(name: .long, help: ArgumentHelp(
        "Limit analysis to one or more languages when using --source" +
        " (\(LanguageNameCatalog.standard.namesList))." +
        " Repeat the flag for multiple: --language kotlin --language java."
    ))
    var language: [LanguageOption] = []

    /// Validates that exactly one of `--from` / `--source` is provided. Call from the command's
    /// `validate()` — ArgumentParser doesn't invoke `validate()` on option groups.
    func validate() throws {
        if from == nil && source == nil {
            throw ValidationError("Either --from or --source must be specified.")
        }
        if from != nil && source != nil {
            throw ValidationError("Specify either --from or --source, not both.")
        }
    }

    func resolve() async throws -> CodeArtifact {
        try await Self.resolve(from: from, source: source, language: language)
    }

    /// Also used by commands loading more than one artifact (e.g. `diff`'s old/new sides).
    static func resolve(
        from: String?, source: String?, language: [LanguageOption], service: AnalysisService = .standard
    ) async throws -> CodeArtifact {
        let artifact: CodeArtifact
        if let from {
            artifact = try loadStored(from)
        } else if let source {
            let url = URL(fileURLWithPath: source).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ValidationError("Source directory does not exist: \(source)")
            }
            artifact = try await service.analyzeProject(
                at: url, allowedLanguages: language.map(\.sourceLanguage)
            )
        } else {
            throw ValidationError("Either --from or --source must be specified.")
        }
        artifact.warnIfLowHealth()
        return artifact
    }

    /// Tries `--from` as a `.json` path, then a source directory with a stored entry, then a stored name.
    static func loadStored(_ value: String) throws -> CodeArtifact {
        let directURL = URL(fileURLWithPath: value)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directURL.path, isDirectory: &isDirectory)
        let description = "Stored analysis '\(value)'"

        if exists, !isDirectory.boolValue {
            let data = try Data(contentsOf: directURL)
            let header = try? JSONDecoder().decode(StoredSchemaVersion.self, from: data)
            try header?.validate(describedAs: description)
            do {
                return try JSONDecoder().decode(CodeArtifact.self, from: data)
            } catch is DecodingError {
                if let header, header.schemaVersion != CodeArtifact.currentSchemaVersion {
                    throw header.mismatch(describedAs: description)
                }
                throw ValidationError(
                    "'\(value)' is not an Açaí analysis. Pass a .json file written by "
                    + "`acai analyze --output <file>.json`, or the name of a stored analysis."
                )
            }
        }

        let store = AnalysisStore.standard

        if exists, isDirectory.boolValue {
            let resolvedPath = directURL.standardizedFileURL.resolvingSymlinksInPath().path
            let lookup = store.lookup(forResolvedPath: resolvedPath)
            if let artifact = try artifact(from: lookup, describedAs: description) {
                return artifact
            }
            throw ValidationError(
                "No stored analysis found for '\(value)'. Run `acai store` or pass --source to analyze it."
            )
        }

        if let artifact = try artifact(from: store.lookup(named: value), describedAs: description) {
            return artifact
        }
        guard FileManager.default.fileExists(atPath: store.url(forName: value).path) else {
            throw ValidationError(
                "Could not find analysis '\(value)'. "
                + "Provide a path to a .json file or the name of a stored analysis."
            )
        }
        throw ValidationError(
            "Stored analysis '\(value)' was produced by an older Açaí version and can no longer be read. "
            + "Re-run `acai analyze` / `acai store` to regenerate it."
        )
    }

    /// Unwraps a store lookup into its artifact, validating its schema version — `nil` only for
    /// `.absent`, so each caller supplies its own "nothing there" message.
    private static func artifact(
        from lookup: AnalysisStore.Lookup, describedAs description: String
    ) throws -> CodeArtifact? {
        switch lookup {
        case .entry(let entry):
            try entry.artifact.validatingSchemaVersion(describedAs: description)
            return entry.artifact
        case .absent:
            return nil
        }
    }
}

extension CodeArtifact {
    /// Rejects a stored analysis this build's schema doesn't cover, naming both versions rather than
    /// letting the mismatch surface later as some unrelated decode or usage failure.
    fileprivate func validatingSchemaVersion(describedAs description: String) throws {
        try StoredSchemaVersion(schemaVersion: schemaVersion).validate(describedAs: description)
    }
}

/// Read before the whole artifact, so a newer build's changed shape is reported as a version mismatch.
private struct StoredSchemaVersion: Decodable {
    let schemaVersion: Int

    func validate(describedAs description: String) throws {
        guard schemaVersion <= CodeArtifact.currentSchemaVersion else {
            throw mismatch(describedAs: description)
        }
    }

    func mismatch(describedAs description: String) -> ValidationError {
        ValidationError(
            "\(description) was produced by a different Açaí version: it has schema version "
            + "\(schemaVersion) and this build reads up to \(CodeArtifact.currentSchemaVersion). "
            + "Update Açaí to read it, or regenerate it with this build."
        )
    }
}
