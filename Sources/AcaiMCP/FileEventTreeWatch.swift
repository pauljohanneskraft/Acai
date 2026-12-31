#if os(macOS)
import CoreServices
import Foundation

final class FileEventTreeWatch: TreeWatch, @unchecked Sendable {
    private let queue: DispatchQueue
    private let flag: ChangeFlag
    private let stream: FSEventStreamRef

    /// `nil` on a network volume, whose other clients' edits cause no events here.
    init?(directory: URL) {
        guard let volume = try? directory.resourceValues(forKeys: [.volumeIsLocalKey, .canonicalPathKey]),
              volume.volumeIsLocal == true, let path = volume.canonicalPath else { return nil }
        let queue = DispatchQueue(label: "acai.tree-watch")
        let flag = ChangeFlag()
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(flag).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        guard let stream = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<ChangeFlag>.fromOpaque(info).takeUnretainedValue().raise()
            },
            &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot)
        ) else { return nil }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.queue = queue
        self.flag = flag
        self.stream = stream
    }

    var hasChanged: Bool {
        if flag.isRaised { return true }
        FSEventStreamFlushSync(stream)
        return flag.isRaised
    }

    /// On the callback's queue, so no callback outlives `flag`.
    deinit {
        queue.sync {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
        }
        FSEventStreamRelease(stream)
    }
}

private final class ChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false

    var isRaised: Bool { lock.withLock { raised } }

    func raise() {
        lock.withLock { raised = true }
    }
}
#endif
