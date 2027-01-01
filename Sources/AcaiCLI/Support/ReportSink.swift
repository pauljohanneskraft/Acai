import Foundation

protocol ReportSink {
    func write(_ text: String) throws
    func write(_ data: Data) throws
}

struct FileHandleSink: ReportSink {
    let handle: FileHandle
    let name: String

    func write(_ text: String) throws {
        try write(Data(text.utf8))
    }

    func write(_ data: Data) throws {
        do {
            try handle.write(contentsOf: data)
        } catch {
            let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
            guard let cause, cause.domain == NSPOSIXErrorDomain else { throw error }
            throw OutputFileError(path: name, code: Int32(cause.code))
        }
    }
}
