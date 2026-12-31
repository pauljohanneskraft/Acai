import Foundation

/// The events of a watched tree and of a directory of numbered marker files, in the order they happened.
final class TreeEventLog: @unchecked Sendable {
    private let markerDirectory: String
    private let condition = NSCondition()
    private var treeHasChanged = false
    private var lastMarker = 0
    private var markerCount = 0

    init(markerDirectory: String) {
        self.markerDirectory = markerDirectory
    }

    func record(_ paths: [String]) {
        condition.withLock {
            for path in paths {
                if path.hasPrefix(markerDirectory + "/") {
                    lastMarker = max(lastMarker, Int(path.dropFirst(markerDirectory.count + 1)) ?? 0)
                } else if path != markerDirectory {
                    treeHasChanged = true
                }
            }
            condition.broadcast()
        }
    }

    func nextMarker() -> Int {
        condition.withLock {
            markerCount += 1
            return markerCount
        }
    }

    var hasRecordedChange: Bool { condition.withLock { treeHasChanged } }

    /// `true` as well when `marker` doesn't arrive in time, because an earlier change may be missing too.
    func hasChange(before marker: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        return condition.withLock {
            while !treeHasChanged, lastMarker < marker {
                guard condition.wait(until: deadline) else { break }
            }
            return treeHasChanged || lastMarker < marker
        }
    }
}
