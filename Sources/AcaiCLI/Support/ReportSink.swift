import Foundation

protocol ReportSink {
    func write(_ text: String) throws
    func write(_ data: Data) throws
}

struct FileHandleSink: ReportSink {
    let handle: FileHandle

    func write(_ text: String) throws {
        try write(Data(text.utf8))
    }

    func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
    }
}
