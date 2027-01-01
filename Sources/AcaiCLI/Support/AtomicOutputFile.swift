import Foundation

struct AtomicOutputFile {
    let path: String

    /// Replaces the file only once `body` has written all of it.
    func write(_ body: (FileHandleSink) throws -> Void) throws {
        let destination = URL(fileURLWithPath: path)
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".acai-\(UUID().uuidString)")
        let descriptor = open(staging.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        guard descriptor >= 0 else { throw OutputFileError(path: path, code: errno) }
        var earlier = stat()
        if stat(destination.path, &earlier) == 0 { fchmod(descriptor, earlier.st_mode & 0o777) }
        let handle = FileHandle(fileDescriptor: descriptor)
        do {
            try body(FileHandleSink(handle: handle))
            try handle.close()
            guard rename(staging.path, destination.path) == 0 else {
                throw OutputFileError(path: path, code: errno)
            }
        } catch {
            try? handle.close()
            unlink(staging.path)
            throw error
        }
    }
}

struct OutputFileError: LocalizedError {
    let path: String
    let code: Int32

    var errorDescription: String? {
        "Could not write to \(path): \(String(cString: strerror(code)))."
    }
}
