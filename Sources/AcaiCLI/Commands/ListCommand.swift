import ArgumentParser
import Foundation
import AcaiLibrary

extension AcaiCommand {
    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List all stored analyses"
        )

        mutating func run() throws {
            for line in lines(for: .standard) {
                print(line)
            }
        }

        func lines(for store: FragmentStore) -> [String] {
            let names = store.storedNames
            guard !names.isEmpty else { return ["No stored analyses found."] }
            return [
                Row(name: "NAME", language: "LANGUAGE", types: "TYPES", files: "FILES", path: "PATH").formatted,
                String(repeating: "-", count: 70)
            ] + names.map { row(named: $0, in: store).formatted }
        }

        private func row(named name: String, in store: FragmentStore) -> Row {
            guard case .found(let analysis) = store.lookup(named: name) else {
                return Row(name: name, language: "(error reading)", types: "", files: "", path: "")
            }
            return Row(
                name: name,
                language: analysis.sourceLanguage.rawValue,
                types: String(analysis.typeCount),
                files: String(analysis.fileCount),
                path: analysis.sourcePath
            )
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
