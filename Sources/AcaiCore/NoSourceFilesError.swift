import Foundation

/// Discovery found nothing to analyze. What to change is worded by the surface that reports it.
public struct NoSourceFilesError: LocalizedError, Equatable {
    public let directory: URL
    /// Empty when no language filter was given.
    public let requestedLanguages: [CodeArtifact.SourceLanguage]

    public init(directory: URL, requestedLanguages: [CodeArtifact.SourceLanguage]) {
        self.directory = directory
        self.requestedLanguages = requestedLanguages
    }

    public var errorDescription: String? {
        let languages = requestedLanguages.map(\.rawValue).joined(separator: "/")
        let sources = languages.isEmpty ? "source files" : "\(languages) source files"
        return "Could not discover any \(sources) in \(directory.path)."
    }
}
