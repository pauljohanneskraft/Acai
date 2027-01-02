import Testing
import Foundation
@testable import AcaiCore

@Suite("Metadata Codable Round Trip Tests")
struct MetadataRoundTripTests {

    /// Every `Metadata` field set to a non-default value, so a field added without a matching
    /// `Codable` member fails here instead of silently not persisting.
    @Test func fullyPopulatedMetadata() throws {
        let original = CodeArtifact.Metadata(
            sourceLanguage: .swift,
            filePaths: ["Sources/A/A.swift", "Sources/B/B.swift"],
            toolVersion: "1.2.3",
            parseDiagnostics: [
                ParseDiagnostic(
                    location: SourceLocation(filePath: "Sources/A/A.swift", line: 3, column: 7),
                    kind: .missing,
                    message: "expected '}'"
                )
            ],
            discoveredRoots: [
                CodeArtifact.DiscoveredRoot(
                    path: ".",
                    detector: "SwiftPackageManagerDetector",
                    languages: [.swift],
                    sourceDirs: ["Sources", "Tests"]
                ),
                CodeArtifact.DiscoveredRoot(
                    path: "web",
                    detector: "FallbackDetector",
                    languages: [.typeScript, .javaScript],
                    sourceDirs: ["web"],
                    isFallback: true
                )
            ],
            imports: ["Sources/A/A.swift": [.init(module: "B")], "Sources/B/B.swift": []]
        )
        #expect(try roundTrip(original) == original)
    }

    /// An empty `discoveredRoots` is written as an empty array rather than omitted, so the key is
    /// always present and a reader never has to distinguish "absent" from "none discovered".
    @Test func emptyDiscoveredRootsStillEncodesTheKey() throws {
        let metadata = CodeArtifact.Metadata(sourceLanguage: .swift, filePaths: ["A.swift"])
        let data = try JSONEncoder().encode(metadata)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["discoveredRoots"] is [Any])
        #expect(try roundTrip(metadata) == metadata)
    }

    @Test func metadataOfAnEarlierSchemaWithoutImportsIsNotRead() {
        let earlierJSON = Data("""
        {"sourceLanguage":"swift","filePaths":["A.swift"],"parseDiagnostics":[],"discoveredRoots":[]}
        """.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(CodeArtifact.Metadata.self, from: earlierJSON)
        }
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
