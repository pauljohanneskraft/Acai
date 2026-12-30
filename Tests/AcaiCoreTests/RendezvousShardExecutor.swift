import Foundation
import AcaiCore
import AcaiTestSupport

/// Holds each pass's first shard until a second one runs beside it, and records whether one came.
final class RendezvousShardExecutor: ShardExecutor {
    struct Pass {
        var active = 0
        var overlapped = false
    }

    private let wrapped: any ShardExecutor
    private let records = Locked<[Pass]>([])
    private let condition = NSCondition()

    init(_ wrapped: any ShardExecutor) {
        self.wrapped = wrapped
    }

    /// Only passes with more than one shard, since a single shard has nothing to overlap.
    var passes: [Pass] { records.value }

    func run(shards count: Int, _ work: @escaping @Sendable (Int) -> Void) {
        guard count > 1 else { return wrapped.run(shards: count, work) }
        let pass = records.withValue { passes in
            passes.append(Pass())
            return passes.count - 1
        }
        wrapped.run(shards: count) { shard in
            self.meetAnotherShard(of: pass)
            work(shard)
            self.condition.withLock { self.records.withValue { $0[pass].active -= 1 } }
        }
    }

    private func meetAnotherShard(of pass: Int) {
        condition.withLock {
            records.withValue { passes in
                passes[pass].active += 1
                if passes[pass].active > 1 { passes[pass].overlapped = true }
            }
            condition.broadcast()
            let deadline = Date().addingTimeInterval(5)
            while !records.value[pass].overlapped, condition.wait(until: deadline) {}
        }
    }
}
