import Foundation

/// Injected per ``FragmentStore`` rather than static, so suites running in one process don't mix totals.
public final class FragmentStoreActivity: @unchecked Sendable {
    private let lock = NSLock()
    private var decoded = 0
    private var encoded = 0
    private var written = 0

    public init() {}

    public var fragmentsDecoded: Int { lock.withLock { decoded } }

    public var fragmentsEncoded: Int { lock.withLock { encoded } }

    public var bytesWritten: Int { lock.withLock { written } }

    func recordDecodedFragment() {
        lock.withLock { decoded += 1 }
    }

    func recordEncodedFragment() {
        lock.withLock { encoded += 1 }
    }

    func recordWrite(ofBytes count: Int) {
        lock.withLock { written += count }
    }
}
