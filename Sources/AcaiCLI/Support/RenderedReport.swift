import Foundation
import AcaiCore

enum RenderedReport {
    case text(String)
    case json(any Encodable, pretty: Bool)

    func write(to sink: some ReportSink) throws {
        switch self {
        case .text(let text):
            try sink.write(text)
        case .json(let artifact as CodeArtifact, pretty: false):
            try ArtifactJSONReport(artifact: artifact).write(to: sink)
        case .json(let value, let pretty):
            try JSONReport(value: value, pretty: pretty).write(to: sink)
        }
    }

    func writeOutput(
        to path: String?, label: String,
        standardOutput: some ReportSink = FileHandleSink(handle: .standardOutput, name: "standard output")
    ) throws {
        guard let path else {
            try write(to: standardOutput)
            try standardOutput.write("\n")
            return
        }
        try AtomicOutputFile(path: path).write { try write(to: $0) }
        print("Wrote \(label) to \(path)")
    }
}
