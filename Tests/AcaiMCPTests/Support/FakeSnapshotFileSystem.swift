import AcaiTestSupport
import Foundation
@testable import AcaiMCP

/// Asks the real disk and counts every question. A test marks the watched tree as changed itself.
final class FakeSnapshotFileSystem: SnapshotFileSystem {
    final class Watch: TreeWatch {
        let changed = Locked(false)
        let checkCount = Locked(0)
        var hasChanged: Bool {
            checkCount.withValue { $0 += 1 }
            return changed.value
        }
    }

    let readCount = Locked(0)
    let watches = Locked<[Watch]>([])
    private let canWatch: Bool
    private let disk = LocalSnapshotFileSystem()

    init(canWatch: Bool = true) {
        self.canWatch = canWatch
    }

    func resolvedURL(for path: String) -> URL {
        readCount.withValue { $0 += 1 }
        return disk.resolvedURL(for: path)
    }

    func isDirectory(at url: URL) -> Bool? {
        readCount.withValue { $0 += 1 }
        return disk.isDirectory(at: url)
    }

    func watchTree(at url: URL) -> (any TreeWatch)? {
        guard canWatch else { return nil }
        let watch = Watch()
        watches.withValue { $0.append(watch) }
        return watch
    }
}
