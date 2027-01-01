import Foundation

/// An artifact holds languages with no registered configuration, so nothing could classify its types.
public struct UnregisteredLanguageError: LocalizedError, Equatable {
    public let languages: [CodeArtifact.SourceLanguage]

    public init(languages: [CodeArtifact.SourceLanguage]) {
        self.languages = languages
    }

    public var languageNames: String {
        languages.map(\.rawValue).joined(separator: ", ")
    }

    public var errorDescription: String? {
        "The analysis contains code in a language this build of Açaí does not support: \(languageNames)."
    }
}
