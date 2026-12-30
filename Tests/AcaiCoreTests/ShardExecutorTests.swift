import Foundation
import Testing
@testable import AcaiCore
import AcaiTestSupport

@Suite("Shard executor", .timeLimit(.minutes(1)))
struct ShardExecutorTests {

    @Test(arguments: [1, 4], [0, 1, 7, 128, 1_000])
    func mappingKeepsTheElementsOrder(workers: Int, count: Int) {
        let elements = Array(0..<count)
        let mapped = ConcurrentShardExecutor(maximumWorkers: workers).map(elements) { $0 * 2 }
        #expect(mapped == elements.map { $0 * 2 })
    }

    @Test(arguments: [1, 4])
    func everyShardHasRunOnceWhenRunReturns(workers: Int) {
        let runs = Locked<[Int]>([])
        ConcurrentShardExecutor(maximumWorkers: workers).run(shards: 50) { shard in
            Thread.sleep(forTimeInterval: 0.001)
            runs.withValue { $0.append(shard) }
        }
        #expect(runs.withValue { $0.sorted() } == Array(0..<50))
    }

    @Test(arguments: [1, 2])
    func noMoreThanTheMaximumRunAtOnce(workers: Int) {
        let active = Locked((now: 0, peak: 0))
        ConcurrentShardExecutor(maximumWorkers: workers).run(shards: 40) { _ in
            active.withValue { $0 = ($0.now + 1, max($0.peak, $0.now + 1)) }
            Thread.sleep(forTimeInterval: 0.002)
            active.withValue { $0.now -= 1 }
        }
        #expect(active.withValue { $0.peak } <= workers)
    }

    @Test func aShardsOwnShardsRunConcurrently() {
        let executor = RendezvousShardExecutor(ConcurrentShardExecutor(maximumWorkers: 2))
        executor.run(shards: 2) { _ in executor.run(shards: 2) { _ in } }
        #expect(executor.passes.count == 3)
        #expect(executor.passes.allSatisfy { $0.overlapped })
    }
}
