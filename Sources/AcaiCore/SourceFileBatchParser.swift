import Foundation

/// Reads and parses one spec's source files concurrently, returning them in their original order so
/// the outcome is identical to serial parsing.
struct SourceFileBatchParser {

    struct Outcome {
        var files: [ParsedFile] = []
        var diagnostics: [ParseDiagnostic] = []
    }

    let codeParser: any CodeParser

    let rootURL: URL

    /// `nil` derives the cap from the processor count.
    let concurrencyLimit: Int?

    let maximumFileBytes: Int

    let sharedParses: SharedParses?

    /// `nil` parses every file and stores none.
    let fragments: ProjectFragments?

    func parse(_ files: [URL]) async throws -> Outcome {
        guard !files.isEmpty else { return Outcome() }
        var outcomeByIndex = [FileOutcome?](repeating: nil, count: files.count)
        let concurrency = concurrencyLimit ?? ProcessInfo.processInfo.activeProcessorCount
        let limit = max(1, min(files.count, concurrency))
        try await withThrowingTaskGroup(of: (index: Int, outcome: FileOutcome).self) { group in
            var cursor = 0
            func scheduleNext() {
                guard cursor < files.count else { return }
                let index = cursor
                cursor += 1
                let file = files[index]
                group.addTask {
                    try Task.checkCancellation()
                    let outcome = await self.outcome(for: file)
                    try Task.checkCancellation()
                    return (index, outcome)
                }
            }
            for _ in 0..<limit { scheduleNext() }
            while let next = try await group.next() {
                outcomeByIndex[next.index] = next.outcome
                scheduleNext()
            }
        }
        return merge(outcomeByIndex)
    }

    // MARK: - One file

    /// A read failure becomes a `.unreadable` diagnostic rather than failing the whole batch.
    private func outcome(for file: URL) async -> FileOutcome {
        let relativePath = file.relativePath(from: rootURL)
        let fingerprint = SourceFileFingerprint(file: file)
        if let size = fingerprint?.size, size > maximumFileBytes {
            return .diagnostic(ParseDiagnostic(
                location: SourceLocation(filePath: relativePath, line: 0, column: 0),
                kind: .skipped,
                message: "\(size) bytes, over the \(maximumFileBytes)-byte per-file ceiling"
            ))
        }
        if let fragments, let fingerprint, let unchanged = await fragments.unchangedFile(
            at: relativePath, language: codeParser.language, fingerprint: fingerprint
        ) {
            return .parsed(unchanged)
        }
        let content: Data
        do {
            content = try Data(contentsOf: file)
        } catch {
            return .diagnostic(ParseDiagnostic(
                location: SourceLocation(filePath: relativePath, line: 0, column: 0),
                kind: .unreadable,
                message: error.localizedDescription
            ))
        }
        guard let fragments, let fingerprint else {
            return .parsed(ParsedFile(artifact: await parse(content, as: relativePath)))
        }
        let digest = fragments.store.digest(
            ofFragmentFor: content, at: relativePath, language: codeParser.language)
        if let known = await fragments.storedFile(digest, at: relativePath, fingerprint: fingerprint) {
            return .parsed(known)
        }
        return .parsed(await fragments.store(
            parse(content, as: relativePath), as: digest, at: relativePath, fingerprint: fingerprint))
    }

    private func parse(_ content: Data, as relativePath: String) async -> CodeArtifact {
        if let source = String(data: content, encoding: .utf8) {
            return await artifact(parsing: source, as: relativePath)
        }
        // The failable initializer returns nil for invalid UTF-8; replacing those bytes is the point.
        // swiftlint:disable:next optional_data_string_conversion
        var parsed = await artifact(parsing: String(decoding: content, as: UTF8.self), as: relativePath)
        parsed.metadata.parseDiagnostics.append(ParseDiagnostic(
            location: SourceLocation(filePath: relativePath, line: 0, column: 0),
            kind: .lossyDecoding,
            message: "\(relativePath) is not valid UTF-8. Every invalid byte was replaced with "
                + "U+FFFD, so an identifier spelled with one is not the one in the source."
        ))
        return parsed
    }

    private func artifact(parsing source: String, as fileName: String) async -> CodeArtifact {
        guard let sharedParses else {
            return await codeParser.parsedOnALargeStack(source: source, fileName: fileName)
        }
        return await sharedParses.artifact(parsing: source, as: fileName, with: codeParser)
    }

    // MARK: - Merging

    private func merge(_ outcomeByIndex: [FileOutcome?]) -> Outcome {
        outcomeByIndex.reduce(into: Outcome()) { merged, outcome in
            switch outcome {
            case .parsed(let file):
                merged.files.append(file)
            case .diagnostic(let diagnostic):
                merged.diagnostics.append(diagnostic)
            case nil:
                break
            }
        }
    }
}

/// One file's raw parse, with its place in the ``FragmentStore`` when the analysis has one.
struct ParsedFile: Sendable {
    let artifact: CodeArtifact
    var record: StoredRecord?

    struct StoredRecord: Sendable {
        let path: String
        let file: ProjectIndex.File
    }
}

private enum FileOutcome: Sendable {
    case parsed(ParsedFile)
    case diagnostic(ParseDiagnostic)
}
