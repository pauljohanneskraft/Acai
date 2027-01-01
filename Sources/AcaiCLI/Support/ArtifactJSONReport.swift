import Foundation
import AcaiCore

/// Encodes in batches: `JSONEncoder` holds a whole document as a tree several times the size of its output.
struct ArtifactJSONReport {
    let artifact: CodeArtifact
    var batchSize = 256

    func write(to sink: some ReportSink) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try sink.write(Data(#"{"freestandingFunctions":"#.utf8))
        try writeArray(artifact.freestandingFunctions, with: encoder, to: sink)
        try sink.write(Data(#","globalVariables":"#.utf8))
        try writeArray(artifact.globalVariables, with: encoder, to: sink)
        try sink.write(Data(#","metadata":"#.utf8))
        try sink.write(encoder.encode(artifact.metadata))
        try sink.write(Data(#","relationships":"#.utf8))
        try writeArray(artifact.relationships, with: encoder, to: sink)
        try sink.write(Data(#","schemaVersion":\#(artifact.schemaVersion),"types":"#.utf8))
        try writeArray(artifact.types, with: encoder, to: sink)
        try sink.write(Data("}".utf8))
    }

    private func writeArray(
        _ elements: [some Encodable], with encoder: JSONEncoder, to sink: some ReportSink
    ) throws {
        try sink.write(Data("[".utf8))
        for start in stride(from: 0, to: elements.count, by: batchSize) {
            if start > 0 { try sink.write(Data(",".utf8)) }
            let batch = Array(elements[start..<min(start + batchSize, elements.count)])
            try sink.write(encoder.encode(batch).dropFirst().dropLast())
        }
        try sink.write(Data("]".utf8))
    }
}
