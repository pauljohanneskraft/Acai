import AcaiAppModel
import Foundation
import Observation

/// **Cancellation:** `run` always gives its `operation` a real `Task` to cooperate with, so
/// cancelling here stops the work itself, not just whether its result gets applied.
///
/// **Interruption:** a resumable operation stays in the on-disk ledger while it runs, so one a killed
/// process never finished is reported at the next launch as `interruptedOperations`.
@MainActor
@Observable
final class ActivityCenter {
    private(set) var operations: [ActivityOperation] = []
    /// Work an earlier launch started and never finished, oldest first.
    private(set) var interruptedOperations: [InterruptedOperationRecord] = []

    /// Where a failed ledger write is reported.
    @ObservationIgnored var onPersistenceFailure: (@MainActor (any Error) -> Void)?
    @ObservationIgnored var notifier: OperationNotifier?
    @ObservationIgnored var locateCodebase: (@MainActor (UUID) -> (projectID: UUID, name: String)?)?

    private let store: InterruptedOperationStore?
    private let backgroundTask: (any BackgroundTaskAsserting)?
    @ObservationIgnored private var openUserActions = 0
    @ObservationIgnored private var reclaimed: Set<ActivityOperation.ID> = []
    /// Observed, not ignored: a banner's body reads it through `isRedoing`.
    private var ledger = ActivityLedger()
    /// Each write awaits the one before it, so an older snapshot never lands last.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    /// A `nil` store keeps the ledger in memory only.
    init(store: InterruptedOperationStore? = nil, backgroundTask: (any BackgroundTaskAsserting)? = nil) {
        self.store = store
        self.backgroundTask = backgroundTask
        guard let store else { return }
        let loaded = store.load()
        ledger = reconciled(loaded)
        interruptedOperations = ledger.interrupted
        if ledger != loaded { persist() }
    }

    /// A `nil` `backgroundTask` takes the platform's own.
    convenience init(baseDir: URL, backgroundTask: (any BackgroundTaskAsserting)? = nil) {
        #if os(iOS)
        self.init(
            store: InterruptedOperationStore(baseDir: baseDir),
            backgroundTask: backgroundTask ?? UIKitBackgroundTaskAssertion())
        #else
        self.init(store: InterruptedOperationStore(baseDir: baseDir), backgroundTask: backgroundTask)
        #endif
    }

    func isBusy(_ subject: ActivityOperation.Subject) -> Bool {
        guard subject != .none else { return false }
        return operations.contains { $0.subject == subject }
    }

    func operation(for subject: ActivityOperation.Subject) -> ActivityOperation? {
        guard subject != .none else { return nil }
        return operations.first { $0.subject == subject }
    }

    func cancel(_ id: ActivityOperation.ID) {
        operations.first { $0.id == id }?.requestCancel()
    }

    /// Returns the operation's result, or `nil` if it was cancelled before finishing — callers must
    /// treat `nil` as "don't apply/persist/report anything," not as a failure worth surfacing.
    func run<T: Sendable>(
        title: LocalizedStringResource,
        kind: ActivityOperation.Kind,
        subject: ActivityOperation.Subject = .none,
        resumption: InterruptedOperationRecord.Resumption? = nil,
        priority: TaskPriority = .userInitiated,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T? {
        try await run(
            title: title, kind: kind, subject: subject, resumption: resumption, priority: priority
        ) { _ in try await operation() }
    }

    /// Hands `operation` a progress sink it can call (from any thread) to drive the row's
    /// determinate progress bar instead of an indeterminate spinner. Reports are throttled via
    /// `ActivityProgressGate` so a callback firing on every packet doesn't queue a flood of
    /// main-actor hops. A `resumption` is what a relaunch offers if the process dies before this ends.
    func run<T: Sendable>(
        title: LocalizedStringResource,
        kind: ActivityOperation.Kind,
        subject: ActivityOperation.Subject = .none,
        resumption: InterruptedOperationRecord.Resumption? = nil,
        priority: TaskPriority = .userInitiated,
        _ operation: @escaping @Sendable (@escaping @Sendable (Double) -> Void) async throws -> T
    ) async throws -> T? {
        try await performUserAction {
            let id = UUID()
            let gate = ActivityProgressGate()
            let onProgress: @Sendable (Double) -> Void = { [weak self] progress in
                guard gate.advance(to: progress) else { return }
                Task(priority: priority) { @MainActor in self?.updateProgress(id, progress: progress) }
            }
            let task = Task<T, any Error>(priority: priority) { try await operation(onProgress) }
            let registered = ActivityOperation(
                id: id, title: title, kind: kind, subject: subject, progress: nil,
                requestCancel: { task.cancel() }
            )
            operations.append(registered)
            if let resumption {
                begin(InterruptedOperationRecord(
                    id: id, kind: kind, resumption: resumption, startedAt: registered.startedAt))
            }
            let notifiable = resumption.flatMap { self.notifiable($0) }
            if let notifiable {
                notifier?.started(notifiable)
            }
            var outcome: OperationCompletionNotice.Outcome?
            defer {
                operations.removeAll { $0.id == id }
                end(id, succeeded: outcome == .succeeded)
                if let notifiable {
                    notifier?.finished(notifiable, outcome: outcome)
                }
            }
            do {
                let result = try await awaitCancellable(task)
                outcome = result == nil ? nil : .succeeded
                return result
            } catch {
                outcome = .failed
                throw error
            }
        }
    }

    /// What a resumable operation announces when it ends; `nil` for work too short to leave during.
    private func notifiable(_ resumption: InterruptedOperationRecord.Resumption) -> NotifiableOperation? {
        switch resumption {
        case .reindex(let codebaseID):
            return notifiable(.reindex, codebaseID: codebaseID)
        case .exportAtlas(let codebaseID):
            return notifiable(.exportAtlas, codebaseID: codebaseID)
        case .clone(let request):
            return NotifiableOperation(
                work: .clone, projectID: request.projectID, codebaseID: request.codebaseID, codebaseName: request.name)
        case .pull, .switchRef:
            return nil
        }
    }

    private func notifiable(_ work: NotifiableOperation.Work, codebaseID: UUID) -> NotifiableOperation? {
        guard let codebase = locateCodebase?(codebaseID) else { return nil }
        return NotifiableOperation(
            work: work, projectID: codebase.projectID, codebaseID: codebaseID, codebaseName: codebase.name)
    }

    private func awaitCancellable<T: Sendable>(_ task: Task<T, any Error>) async throws -> T? {
        do {
            let value = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            return task.isCancelled ? nil : value
        } catch {
            if task.isCancelled || error is CancellationError { return nil }
            throw error
        }
    }

    func updateProgress(_ id: ActivityOperation.ID, progress: Double?) {
        guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
        operations[index].progress = progress
    }

    /// Awaits the ledger writes already scheduled; tests read the file only after this.
    func flushPersistence() async {
        await lastWrite?.value
    }

    // MARK: - Background Continuation

    /// Background time is held until the whole action, its chained operations and ledger writes included, is done.
    func performUserAction<T>(_ action: () async throws -> T) async rethrows -> T {
        openUserActions += 1
        do {
            let result = try await action()
            await finishUserAction()
            return result
        } catch {
            await finishUserAction()
            throw error
        }
    }

    private func finishUserAction() async {
        await flushPersistence()
        openUserActions -= 1
        if openUserActions == 0 { backgroundTask?.end() }
    }

    func continueInBackground() {
        guard openUserActions > 0 else { return }
        backgroundTask?.begin { [weak self] in self?.interruptForReclaimedBackgroundTime() }
    }

    /// Gives back time already held too, so `continueInBackground` has to come after it.
    func holdBackgroundTime(during work: () -> Void) {
        backgroundTask?.begin {}
        work()
        backgroundTask?.end()
    }

    func stopContinuingInBackground() {
        backgroundTask?.end()
    }

    private func interruptForReclaimedBackgroundTime() {
        reclaimed.formUnion(ledger.inFlight.map(\.id))
        for operation in operations {
            operation.requestCancel()
        }
    }

    // MARK: - Interruption Ledger

    /// The newest unfinished work on an existing codebase, for its screen to offer to resume. An export
    /// left the codebase as it was, so any other interrupted work is reported ahead of it.
    func interruptedOperation(forCodebase codebaseID: UUID) -> InterruptedOperationRecord? {
        let records = interruptedOperations.filter {
            $0.resumption.codebaseWork != nil && $0.resumption.codebaseID == codebaseID
        }
        return records.last { $0.resumption.codebaseWork != .exportAtlas } ?? records.last
    }

    /// Whether work running now would resolve `record` once it finishes.
    func isRedoing(_ record: InterruptedOperationRecord) -> Bool {
        ledger.inFlight.contains { $0.resumption.resolves(record.resumption) }
    }

    func interruptedClones(inProject projectID: UUID) -> [InterruptedOperationRecord] {
        interruptedOperations.filter {
            guard case .clone(let request) = $0.resumption else { return false }
            return request.projectID == projectID
        }
    }

    /// The user chose not to resume it.
    func discardInterruptedOperation(_ id: InterruptedOperationRecord.ID) {
        guard ledger.interrupted.contains(where: { $0.id == id }) else { return }
        ledger.interrupted.removeAll { $0.id == id }
        interruptedOperations = ledger.interrupted
        persist()
    }

    /// Drops records whose subject is gone: a deleted codebase or project, or a clone that did add its codebase.
    func pruneInterruptedOperations(existingCodebaseIDs: Set<UUID>, existingProjectIDs: Set<UUID>) {
        let kept = ledger.interrupted.filter { record in
            guard case .clone(let request) = record.resumption else {
                return existingCodebaseIDs.contains(record.resumption.codebaseID)
            }
            return existingProjectIDs.contains(request.projectID) && !existingCodebaseIDs.contains(request.codebaseID)
        }
        guard kept != ledger.interrupted else { return }
        ledger.interrupted = kept
        interruptedOperations = kept
        persist()
    }

    /// Whatever the loaded ledger still calls in flight was running when the process stopped.
    private func reconciled(_ loaded: ActivityLedger) -> ActivityLedger {
        var ledger = loaded
        ledger.interrupted = withoutSuperseded(loaded.interrupted + loaded.inFlight)
        ledger.inFlight = []
        return ledger
    }

    /// Oldest first, without any record that a newer one's resumption would also resolve.
    private func withoutSuperseded(_ records: [InterruptedOperationRecord]) -> [InterruptedOperationRecord] {
        var kept: [InterruptedOperationRecord] = []
        for record in records.sorted(by: { $0.startedAt > $1.startedAt })
        where !kept.contains(where: { $0.resumption.resolves(record.resumption) }) {
            kept.append(record)
        }
        return kept.reversed()
    }

    private func begin(_ record: InterruptedOperationRecord) {
        ledger.inFlight.append(record)
        persist()
    }

    /// Finishing also clears the unfinished records it leaves consistent again.
    private func end(_ id: ActivityOperation.ID, succeeded: Bool) {
        let wasReclaimed = reclaimed.remove(id) != nil
        guard let record = ledger.inFlight.first(where: { $0.id == id }) else { return }
        ledger.inFlight.removeAll { $0.id == id }
        if succeeded {
            ledger.interrupted.removeAll { record.resumption.resolves($0.resumption) }
            interruptedOperations = ledger.interrupted
        } else if wasReclaimed {
            ledger.interrupted = withoutSuperseded(ledger.interrupted + [record])
            interruptedOperations = ledger.interrupted
        }
        persist()
    }

    private func persist() {
        guard let store else { return }
        let ledger = ledger
        let previous = lastWrite
        lastWrite = Task { [weak self] in
            await previous?.value
            do {
                try await Task.detached(priority: .utility) { try store.save(ledger) }.value
            } catch {
                self?.onPersistenceFailure?(error)
            }
        }
    }
}
