import ArgumentParser
import Foundation
import AcaiLibrary

extension AcaiCommand {
    struct Store: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Analyze source code and store the result under a given name"
        )

        @Argument(help: "Name for the stored analysis.")
        var name: String

        @Argument(help: "Path to the source directory to analyze.")
        var sourceDir: String

        @Option(name: .long, help: ArgumentHelp(
            "Limit analysis to one or more languages" +
            " (\(LanguageNameCatalog.standard.namesList))." +
            " Repeat the flag for multiple:" +
            " --language kotlin --language java."
        ))
        var language: [LanguageOption] = []

        mutating func run() async throws {
            let url = URL(fileURLWithPath: sourceDir).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ValidationError("Source directory does not exist: \(sourceDir)")
            }

            let store = FragmentStore.standard
            let artifact: CodeArtifact
            do {
                artifact = try await AnalysisService.standard.storeAnalysis(
                    named: name, of: url, allowedLanguages: language.map(\.sourceLanguage), in: store)
            } catch let error as NoSourceFilesError {
                throw ValidationError(error.commandLineMessage)
            }
            artifact.warnIfLowHealth()
            print("Stored analysis '\(name)' at \(try store.url(forName: name).path)")
        }
    }
}
