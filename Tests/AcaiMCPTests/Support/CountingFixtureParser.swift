import AcaiCore
import Foundation

final class CountingFixtureParser: CodeParser, @unchecked Sendable {
    let language: CodeArtifact.SourceLanguage
    let fileExtensions: [String]
    var configuration: LanguageConfiguration { LanguageConfiguration() }

    /// Runs before each parse, so a test can hold an analysis open.
    private let beforeParsing: @Sendable () -> Void
    private let lock = NSLock()
    private var count = 0

    init(
        _ language: CodeArtifact.SourceLanguage = .init(rawValue: "fixture"), fileExtension: String = "fx",
        beforeParsing: @escaping @Sendable () -> Void = {}
    ) {
        self.language = language
        self.fileExtensions = [fileExtension]
        self.beforeParsing = beforeParsing
    }

    var parsedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func parse(source: String, fileName: String) -> CodeArtifact {
        beforeParsing()
        lock.lock()
        count += 1
        lock.unlock()
        let name = (fileName as NSString).lastPathComponent.replacingOccurrences(of: ".fx", with: "")
        let type = TypeDeclaration(
            id: name, name: name, qualifiedName: name, kind: .class, accessLevel: .public,
            location: .init(filePath: fileName, line: 1, column: 1)
        )
        return CodeArtifact(metadata: .init(sourceLanguage: language, filePaths: [fileName]), types: [type])
    }
}
