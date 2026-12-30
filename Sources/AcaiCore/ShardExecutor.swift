import Foundation

/// Runs the independent shards of one pass.
public protocol ShardExecutor: Sendable {
    /// Calls `work` once for each shard below `count`, in any order, and returns once all of them have run.
    func run(shards count: Int, _ work: @Sendable (Int) -> Void)
}

/// Runs shards on up to `maximumWorkers` threads, the caller's included.
public struct ConcurrentShardExecutor: ShardExecutor {
    public static let standard = ConcurrentShardExecutor(
        maximumWorkers: ProcessInfo.processInfo.activeProcessorCount)

    private let maximumWorkers: Int

    public init(maximumWorkers: Int) {
        self.maximumWorkers = maximumWorkers
    }

    public func run(shards count: Int, _ work: @Sendable (Int) -> Void) {
        let workers = min(maximumWorkers, count)
        guard workers > 1 else {
            for shard in 0..<count { work(shard) }
            return
        }
        let queue = ShardQueue(count: count)
        DispatchQueue.concurrentPerform(iterations: workers) { _ in
            while let shard = queue.next() { work(shard) }
        }
    }
}

extension ShardExecutor {
    /// `transform` of every element, in the elements' order whichever shard finishes first.
    func map<Element: Sendable, Output: Sendable>(
        _ elements: [Element], _ transform: @Sendable (Element) -> Output
    ) -> [Output] {
        let size = max(1, elements.count / Self.shardsPerPass)
        let starts = Array(stride(from: 0, to: elements.count, by: size))
        let outputs = ShardOutputs<Output>()
        run(shards: starts.count) { shard in
            let end = min(starts[shard] + size, elements.count)
            outputs.store(elements[starts[shard]..<end].map(transform), of: shard)
        }
        return outputs.joined(count: starts.count)
    }

    /// Enough to keep every core busy when a few shards cost far more than the rest.
    private static var shardsPerPass: Int { 128 }
}

private final class ShardQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: Range<Int>

    init(count: Int) {
        remaining = 0..<count
    }

    func next() -> Int? {
        lock.withLock { remaining.popFirst() }
    }
}

private final class ShardOutputs<Output: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var outputsByShard: [Int: [Output]] = [:]

    func store(_ outputs: [Output], of shard: Int) {
        lock.withLock { outputsByShard[shard] = outputs }
    }

    func joined(count: Int) -> [Output] {
        lock.withLock { (0..<count).flatMap { outputsByShard[$0, default: []] } }
    }
}
