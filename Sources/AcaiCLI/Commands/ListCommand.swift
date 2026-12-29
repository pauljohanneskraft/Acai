import ArgumentParser
import Foundation
import AcaiLibrary

extension AcaiCommand {
    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List all stored analyses"
        )

        mutating func run() throws {
            let store = FragmentStore.standard
            let names = store.storedNames
            guard !names.isEmpty else {
                print("No stored analyses found.")
                return
            }

            print(Row(name: "NAME", language: "LANGUAGE", types: "TYPES", files: "FILES", path: "PATH").formatted)
            print(String(repeating: "-", count: 70))

            for name in names {
                switch store.lookup(named: name) {
                case .found(let analysis):
                    print(Row(
                        name: name,
                        language: analysis.sourceLanguage.rawValue,
                        types: String(analysis.typeCount),
                        files: String(analysis.fileCount),
                        path: analysis.sourcePath
                    ).formatted)
                case .absent, .partial, .unreadable:
                    print(Row(name: name, language: "(error reading)", types: "", files: "", path: "").formatted)
                }
            }
        }

        /// One line of the `acai list` table. Columns are space-padded to fixed widths;
        /// Swift `String`s can't go through C `%s`, so the table is assembled manually.
        private struct Row {
            var name: String
            var language: String
            var types: String
            var files: String
            var path: String

            var formatted: String {
                name.paddedTrailing(to: 20) + "  "
                    + language.paddedTrailing(to: 12) + "  "
                    + types.paddedLeading(to: 6) + "  "
                    + files.paddedLeading(to: 5) + "  "
                    + path
            }
        }
    }
}
