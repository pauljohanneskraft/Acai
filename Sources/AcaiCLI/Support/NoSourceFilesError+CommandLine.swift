import AcaiLibrary

extension NoSourceFilesError {
    var commandLineMessage: String {
        let hint = requestedLanguages.isEmpty
            ? "Point it at a directory with sources in a supported language: \(LanguageNameCatalog.standard.namesList)."
            : "Change --language, or omit it to analyze every language."
        return "\(localizedDescription) \(hint)"
    }
}
