import Foundation
import AcaiCore

/// Encodes in batches: `JSONEncoder` holds a whole document as a tree several times the size of its output.
struct ArtifactJSONReport {
    let artifact: CodeArtifact
    var batchSize = 32
    /// Encoded side by side and held until written, so this bounds the memory on any number of cores.
    var batchesPerWrite = 64
    var shardExecutor: any ShardExecutor = ConcurrentShardExecutor.standard

    func write(to sink: some ReportSink) throws {
        try sink.write(Data(#"{"freestandingFunctions":"#.utf8))
        try writeArray(artifact.freestandingFunctions, to: sink)
        try sink.write(Data(#","globalVariables":"#.utf8))
        try writeArray(artifact.globalVariables, to: sink)
        try sink.write(Data(#","metadata":"#.utf8))
        try sink.write(encoded(artifact.metadata))
        try sink.write(Data(#","relationships":"#.utf8))
        try writeArray(artifact.relationships, to: sink)
        try sink.write(Data(#","schemaVersion":\#(artifact.schemaVersion),"types":"#.utf8))
        try writeArray(artifact.types, to: sink)
        try sink.write(Data("}".utf8))
    }

    private func writeArray<Element: Encodable & Sendable>(_ elements: [Element], to sink: some ReportSink) throws {
        try sink.write(Data("[".utf8))
        let batchStarts = Array(stride(from: 0, to: elements.count, by: batchSize))
        for window in stride(from: 0, to: batchStarts.count, by: batchesPerWrite) {
            let starts = Array(batchStarts[window..<min(window + batchesPerWrite, batchStarts.count)])
            let batches = shardExecutor.map(starts) { start in
                Result { try encoded(Array(elements[start..<min(start + batchSize, elements.count)])) }
            }
            for (start, batch) in zip(starts, batches) {
                if start > 0 { try sink.write(Data(",".utf8)) }
                try sink.write(batch.get().dropFirst().dropLast())
            }
        }
        try sink.write(Data("]".utf8))
    }

    private func encoded(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }
}
