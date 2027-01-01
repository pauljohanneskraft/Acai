import Foundation

/// Runs only the last action of a burst for the same id, once the burst has stopped.
@MainActor
final class TrailingDebounce {
    private let delay: Duration
    private var pending: [UUID: Task<Void, Never>] = [:]

    init(delay: Duration) {
        self.delay = delay
    }

    func schedule(_ id: UUID, after customDelay: Duration? = nil, _ action: @escaping @MainActor () async -> Void) {
        cancel(id)
        pending[id] = Task { [delay = customDelay ?? delay] in
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            await action()
        }
    }

    func cancel(_ id: UUID) {
        pending.removeValue(forKey: id)?.cancel()
    }

    /// Awaits every scheduled action instead of guessing at the timing.
    func flush() async {
        for action in Array(pending.values) {
            await action.value
        }
    }
}
