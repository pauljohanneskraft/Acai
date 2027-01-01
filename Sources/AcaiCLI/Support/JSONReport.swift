import Foundation

struct JSONReport {
    let value: any Encodable
    let pretty: Bool

    func write(to sink: some ReportSink) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : .sortedKeys
        try sink.write(encoder.encode(value))
    }
}
