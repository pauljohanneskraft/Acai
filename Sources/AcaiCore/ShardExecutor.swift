import Foundation

/// Runs the independent shards of one pass.
public protocol ShardExecutor: Sendable {
    /// Calls `work` once for each shard below `count`, in any order, and returns once all of them have run.
    func run(shards count: Int, _ work: @escaping @Sendable (Int) -> Void)
}

/// Runs shards on up to `maximumWorkers` threads, the caller's included, so a shard may itself run shards.
public struct ConcurrentShardExecutor: ShardExecutor {
    public static let standard = ConcurrentShardExecutor(
        maximumWorkers: ProcessInfo.processInfo.activeProcessorCount)

    private let maximumWorkers: Int
    private let startHelper: @Sendable (@escaping @Sendable () -> Void) -> Void

    /// `startHelper` runs its argument on another thread. A helper that starts late only costs speed.
    public init(
        maximumWorkers: Int,
        startHelper: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = {
            DispatchQueue.global().async(execute: $0)
        }
    ) {
        self.maximumWorkers = maximumWorkers
        self.startHelper = startHelper
    }

    /// `concurrentPerform` would run a nested call's shards one after another.
    public func run(shards count: Int, _ work: @escaping @Sendable (Int) -> Void) {
        let queue = ShardQueue(count: count, work: work)
        for _ in 1..<max(1, min(maximumWorkers, count)) {
            startHelper { queue.drain() }
        }
        queue.drain()
        queue.waitUntilFinished()
    }
}

extension ShardExecutor {
    /// `transform` of every element, in the elements' order whichever shard finishes first.
    public func map<Element: Sendable, Output: Sendable>(
        _ elements: [Element], _ transform: @escaping @Sendable (Element) -> Output
    ) -> [Output] {
        let size = max(1, elements.count / shardsPerPass)
        let starts = Array(stride(from: 0, to: elements.count, by: size))
        let outputs = ShardOutputs<Output>()
        run(shards: starts.count) { shard in
            let end = min(starts[shard] + size, elements.count)
            outputs.store(elements[starts[shard]..<end].map(transform), of: shard)
        }
        return outputs.joined(count: starts.count)
    }

    /// Enough to keep every core busy when a few shards cost far more than the rest.
    private var shardsPerPass: Int { 128 }
}

private final class ShardQueue: @unchecked Sendable {
    private let condition = NSCondition()
    private let work: @Sendable (Int) -> Void
    private var waiting: Range<Int>
    private var unfinished: Int

    init(count: Int, work: @escaping @Sendable (Int) -> Void) {
        self.work = work
        waiting = 0..<count
        unfinished = count
    }

    func drain() {
        while let shard = condition.withLock({ waiting.popFirst() }) {
            work(shard)
            condition.withLock {
                unfinished -= 1
                if unfinished == 0 { condition.broadcast() }
            }
        }
    }

    func waitUntilFinished() {
        condition.withLock {
            while unfinished > 0 { condition.wait() }
        }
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
