import ArgumentParser
import Foundation
import AcaiCore
import AcaiLibrary

/// The shared `--from` / `--source` / `--language` / `--cache` inputs that select the `CodeArtifact` a command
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

    @OptionGroup var parseCache: ParseCacheOption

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
        try await ArtifactRequest(from: from, source: source, language: language, store: parseCache.store).resolve()
    }
}

/// The inputs of one artifact, for a command that loads several or has its own flags for them.
struct ArtifactRequest {
    var from: String?
    var source: String?
    var language: [LanguageOption]
    /// Where a source directory's parses are reused from and kept; `nil` touches nothing on disk.
    var store: FragmentStore?
    var service: AnalysisService = .standard

    func resolve() async throws -> CodeArtifact {
        let artifact: CodeArtifact
        if let from {
            artifact = try await StoredArtifactReference(value: from).load()
        } else if let source {
            let url = URL(fileURLWithPath: source).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ValidationError("Source directory does not exist: \(source)")
            }
            do {
                artifact = try await service.analyzeProject(
                    at: url, allowedLanguages: language.map(\.sourceLanguage),
                    reusing: store.map { AnalysisCache(store: $0, for: url) } ?? .disabled)
            } catch let error as NoSourceFilesError {
                throw ValidationError(error.commandLineMessage)
            }
        } else {
            throw ValidationError("Either --from or --source must be specified.")
        }
        artifact.warnIfLowHealth()
        return artifact
    }
}

struct StoredArtifactReference {
    let value: String

    /// Tries a `.json` path, then a source directory with a complete stored analysis, then a stored name.
    func load() async throws -> CodeArtifact {
        let directURL = URL(fileURLWithPath: value)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: directURL.path, isDirectory: &isDirectory)
        let description = "Stored analysis '\(value)'"

        if exists, !isDirectory.boolValue {
            return try ArtifactFile(url: directURL, argument: value, description: description).decoded()
        }

        let store = FragmentStore.standard
        switch store.lookup(value, inDirectory: exists ? directURL : nil) {
        case .found(let analysis):
            do {
                if let artifact = try await AnalysisService.standard.artifact(from: analysis, in: store) {
                    return artifact
                }
            } catch let error as UnregisteredLanguageError {
                throw error.commandLineError(describing: description)
            }
        case .unreadable(let schemaVersion?):
            try StoredSchemaVersion(schemaVersion: schemaVersion).validate(describedAs: description)
        case .unreadable(nil):
            break
        case .partial:
            throw ValidationError(
                "Only an analysis limited to some languages or files is stored for '\(value)'. "
                + "Run `acai store` without --language, or pass --source to analyze it."
            )
        case .absent where exists:
            throw ValidationError(
                "No stored analysis found for '\(value)'. Run `acai store` or pass --source to analyze it."
            )
        case .absent:
            throw ValidationError(
                "Could not find analysis '\(value)'. "
                + "Provide a path to a .json file or the name of a stored analysis."
            )
        }
        throw ValidationError(
            "\(description) was produced by a different Açaí version or is incomplete, and can no longer be read. "
            + "Re-run `acai store` to regenerate it."
        )
    }
}

private struct ArtifactFile {
    let url: URL
    let argument: String
    let description: String

    func decoded() throws -> CodeArtifact {
        let data = try Data(contentsOf: url)
        let header = try? JSONDecoder().decode(StoredSchemaVersion.self, from: data)
        try header?.validate(describedAs: description)
        do {
            let artifact = try JSONDecoder().decode(CodeArtifact.self, from: data)
            try AnalysisService.standard.registry.validateLanguages(of: artifact)
            return artifact
        } catch let error as UnregisteredLanguageError {
            throw error.commandLineError(describing: description)
        } catch is DecodingError {
            if let header, header.schemaVersion != CodeArtifact.currentSchemaVersion {
                throw header.mismatch(describedAs: description)
            }
            throw ValidationError(
                "'\(argument)' is not an Açaí analysis. Pass a .json file written by "
                + "`acai analyze --output <file>.json`, or the name of a stored analysis."
            )
        }
    }
}

extension FragmentStore {
    /// A name can also be that of a folder here, which wins only with a complete analysis of its own.
    fileprivate func lookup(_ name: String, inDirectory directory: URL?) -> StoredAnalysis.Lookup {
        let named = lookup(named: name)
        guard let directory else { return named }
        let stored = lookup(sourcePath: directory.standardizedFileURL.resolvingSymlinksInPath().path)
        return (stored == .absent || stored == .partial) && named != .absent ? named : stored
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
