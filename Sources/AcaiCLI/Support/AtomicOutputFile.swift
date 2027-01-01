import Foundation

struct AtomicOutputFile {
    let path: String

    private var destination: URL { URL(fileURLWithPath: path) }

    /// Replaces the file only once `body` has written all of it.
    func write(_ body: (FileHandleSink) throws -> Void) throws {
        let staging = stagingFile()
        let contents = try create(staging)
        defer { try? contents.close() }
        // Without a name, the file disappears by itself when the process is stopped.
        unlink(staging.path)
        try body(FileHandleSink(handle: contents, name: path))
        try contents.seek(toOffset: 0)
        try replaceDestination(with: contents)
    }

    private func replaceDestination(with contents: FileHandle) throws {
        let staging = stagingFile()
        let copy = try create(staging)
        do {
            var earlier = stat()
            if stat(destination.path, &earlier) == 0 { fchmod(copy.fileDescriptor, earlier.st_mode & 0o777) }
            let sink = FileHandleSink(handle: copy, name: path)
            while let chunk = try contents.read(upToCount: 1 << 20), !chunk.isEmpty {
                try sink.write(chunk)
            }
            try copy.close()
            guard rename(staging.path, destination.path) == 0 else {
                throw OutputFileError(path: path, code: errno)
            }
        } catch {
            try? copy.close()
            unlink(staging.path)
            throw error
        }
    }

    private func stagingFile() -> URL {
        destination.deletingLastPathComponent().appendingPathComponent(".acai-\(UUID().uuidString)")
    }

    private func create(_ file: URL) throws -> FileHandle {
        let descriptor = open(file.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        guard descriptor >= 0 else { throw OutputFileError(path: path, code: errno) }
        return FileHandle(fileDescriptor: descriptor)
    }
}

struct OutputFileError: LocalizedError {
    let path: String
    let code: Int32

    var errorDescription: String? {
        "Could not write to \(path): \(String(cString: strerror(code)))."
    }
}
