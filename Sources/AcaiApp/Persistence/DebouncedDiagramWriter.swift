import Foundation

enum DiagramSaveTiming {
    case immediate
    /// For edits that arrive in bursts, such as typing and dragging.
    case debounced
}

/// Persists one kind of diagram, coalescing a burst of saves for the same diagram into a single
/// trailing-edge write performed off the main actor.
///
/// Stepping through search matches recentres the canvas on every match, so the canvas transform is
/// saved as fast as the user can hold a key down — each save a synchronous JSON encode plus an
/// atomic file write, which on a large diagram is enough to stutter the pan animation.
@MainActor
final class DebouncedDiagramWriter<Diagram: Identifiable & Encodable & Sendable> where Diagram.ID == UUID {
    private struct WaitingWrite {
        let url: URL
        var timing: DiagramSaveTiming
        let latest: @MainActor () -> Diagram?
        let onFailure: @MainActor (any Error) -> Void
    }

    private let debounce: TrailingDebounce
    private let writer: any StoreWriting
    /// Held for each write, so a trailing one already under way can't land on top of a newer one.
    private let writing = NSLock()
    /// Every scheduled write that hasn't reached the disk yet, a failed one included.
    private var waiting: [UUID: WaitingWrite] = [:]

    init(debounce: Duration, writer: any StoreWriting) {
        self.debounce = TrailingDebounce(delay: debounce)
        self.writer = writer
    }

    /// Writes on the spot, superseding any debounced write for the same diagram.
    func writeNow(_ diagram: Diagram, to url: URL) throws {
        debounce.cancel(diagram.id)
        try writing.withLock { try writer.write(diagram, to: url) }
        waiting[diagram.id] = nil
    }

    /// Waits for a write already under way, which would otherwise put the file back.
    func delete(_ diagramID: UUID, at url: URL) {
        debounce.cancel(diagramID)
        waiting[diagramID] = nil
        writing.withLock { try? FileManager.default.removeItem(at: url) }
    }

    /// Schedules a write off the main actor. `latest` is read when the write happens rather than captured
    /// now, so whatever the burst ended on is what reaches disk.
    func schedule(
        _ diagramID: UUID,
        to url: URL,
        timing: DiagramSaveTiming,
        latest: @escaping @MainActor () -> Diagram?,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        // A debounced save replaces the waiting one, so it must not push back one that was due at once.
        let timing = waiting[diagramID]?.timing == .immediate ? .immediate : timing
        waiting[diagramID] = WaitingWrite(url: url, timing: timing, latest: latest, onFailure: onFailure)
        debounce.schedule(diagramID, after: timing == .immediate ? .zero : nil) { [weak self] in
            await self?.writeWaiting(diagramID)
        }
    }

    /// Awaits every scheduled write, so a caller that needs the trailing write to have happened
    /// doesn't have to guess at the timing.
    func flush() async {
        await debounce.flush()
    }

    /// Writes everything still waiting before it returns, for an app about to be suspended or terminated.
    func flushNow() {
        for write in Array(waiting.values) {
            guard let diagram = write.latest() else { continue }
            do {
                try writeNow(diagram, to: write.url)
            } catch {
                write.onFailure(error)
            }
        }
    }

    private func writeWaiting(_ diagramID: UUID) async {
        guard let write = waiting[diagramID] else { return }
        guard let diagram = write.latest() else {
            waiting[diagramID] = nil
            return
        }
        do {
            try await writeOffMainActor(diagram, to: write.url)
            if !Task.isCancelled { waiting[diagramID] = nil }
        } catch {
            guard !Task.isCancelled else { return }
            waiting[diagramID]?.timing = .debounced
            write.onFailure(error)
        }
    }

    private func writeOffMainActor(_ diagram: Diagram, to url: URL) async throws {
        let write = Task.detached(priority: .utility) { [writer, writing] in
            try writing.withLock {
                guard !Task.isCancelled else { return }
                try writer.write(diagram, to: url)
            }
        }
        try await withTaskCancellationHandler {
            try await write.value
        } onCancel: {
            write.cancel()
        }
    }
}
