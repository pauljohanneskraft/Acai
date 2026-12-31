#if os(macOS)
import CoreServices
import Foundation

/// Events arrive late, so each check waits for the event of a new marker file, which follows those of earlier edits.
final class FileEventTreeWatch: TreeWatch, @unchecked Sendable {
    private let queue: DispatchQueue
    private let log: TreeEventLog
    private let stream: FSEventStreamRef
    private let markerDirectory: URL
    private let timeout: TimeInterval

    /// `nil` unless on the markers' local volume: remote edits cause no events, and volumes share no order.
    init?(directory: URL, timeout: TimeInterval = 0.25) {
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey, .volumeIdentifierKey, .canonicalPathKey]
        let temporaryDirectory = FileManager.default.temporaryDirectory
        guard let tree = try? directory.resourceValues(forKeys: keys),
              let temporary = try? temporaryDirectory.resourceValues(forKeys: keys),
              tree.volumeIsLocal == true, let treePath = tree.canonicalPath,
              let temporaryPath = temporary.canonicalPath, let volume = tree.volumeIdentifier,
              volume.isEqual(temporary.volumeIdentifier) else { return nil }
        let markerDirectory = URL(fileURLWithPath: temporaryPath, isDirectory: true)
            .appendingPathComponent("acai-tree-watch-\(UUID().uuidString)", isDirectory: true)
        let markerPath = temporaryPath + "/" + markerDirectory.lastPathComponent
        do {
            try FileManager.default.createDirectory(at: markerDirectory, withIntermediateDirectories: false)
        } catch {
            return nil
        }

        let queue = DispatchQueue(label: "acai.tree-watch")
        let log = TreeEventLog(markerDirectory: markerPath)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(log).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot
            | kFSEventStreamCreateFlagFileEvents
        guard let stream = FSEventStreamCreate(
            nil,
            { _, info, count, paths, _, _ in
                guard let info else { return }
                let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                Unmanaged<TreeEventLog>.fromOpaque(info).takeUnretainedValue()
                    .record((0..<count).map { String(cString: paths[$0]) })
            },
            &context, [treePath, markerPath] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0,
            FSEventStreamCreateFlags(flags)
        ) else {
            try? FileManager.default.removeItem(at: markerDirectory)
            return nil
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            try? FileManager.default.removeItem(at: markerDirectory)
            return nil
        }
        self.queue = queue
        self.log = log
        self.stream = stream
        self.markerDirectory = markerDirectory
        self.timeout = timeout
    }

    var hasChanged: Bool {
        if log.hasRecordedChange { return true }
        let marker = log.nextMarker()
        let file = markerDirectory.appendingPathComponent("\(marker)")
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else { return true }
        defer { try? FileManager.default.removeItem(at: file) }
        return log.hasChange(before: marker, timeout: timeout)
    }

    /// On the callback's queue, so no callback outlives `log`.
    deinit {
        queue.sync {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
        }
        FSEventStreamRelease(stream)
        try? FileManager.default.removeItem(at: markerDirectory)
    }
}
#endif
