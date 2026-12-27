import Foundation

/// Encodes one generated diagram to its own file. A protocol so a test can count writes instead of
/// inferring them from file contents, which can't tell one write from three.
protocol GeneratedDiagramWriting: Sendable {
    func write(_ diagram: GeneratedDiagram, to url: URL) throws
}

struct JSONGeneratedDiagramWriter: GeneratedDiagramWriting {
    func write(_ diagram: GeneratedDiagram, to url: URL) throws {
        try JSONEncoder().encode(diagram).write(to: url, options: .atomic)
    }
}

/// Persists generated diagrams, coalescing a burst of saves for the same diagram into a single
/// trailing-edge write performed off the main actor.
///
/// Stepping through search matches recentres the canvas on every match, so the canvas transform is
/// saved as fast as the user can hold a key down — each save a synchronous JSON encode plus an
/// atomic file write, which on a large diagram is enough to stutter the pan animation.
@MainActor
final class DebouncedDiagramWriter {
    private struct WaitingWrite {
        let url: URL
        let latest: @MainActor () -> GeneratedDiagram?
        let onFailure: @MainActor (any Error) -> Void
        let timer: Task<Void, Never>
    }

    private let debounce: Duration
    private let writer: any GeneratedDiagramWriting
    /// Held for each write, so a trailing one already under way can't land on top of a newer one.
    private let writing = NSLock()
    /// Every scheduled write that hasn't reached the disk yet, a failed one included.
    private var waiting: [UUID: WaitingWrite] = [:]

    init(debounce: Duration = .milliseconds(400), writer: any GeneratedDiagramWriting = JSONGeneratedDiagramWriter()) {
        self.debounce = debounce
        self.writer = writer
    }

    /// Writes on the spot, superseding any debounced write for the same diagram.
    func writeNow(_ diagram: GeneratedDiagram, to url: URL) throws {
        waiting[diagram.id]?.timer.cancel()
        try writing.withLock { try writer.write(diagram, to: url) }
        waiting[diagram.id] = nil
    }

    /// Waits for a write already under way, which would otherwise put the file back.
    func delete(_ diagramID: UUID, at url: URL) {
        waiting.removeValue(forKey: diagramID)?.timer.cancel()
        writing.withLock { try? FileManager.default.removeItem(at: url) }
    }

    /// Schedules a trailing-edge write. `latest` is read when the write happens rather than captured
    /// now, so whatever the burst ended on is what reaches disk.
    func schedule(
        _ diagramID: UUID,
        to url: URL,
        latest: @escaping @MainActor () -> GeneratedDiagram?,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        waiting[diagramID]?.timer.cancel()
        let timer = Task { [weak self, debounce] in
            guard (try? await Task.sleep(for: debounce)) != nil else { return }
            await self?.writeWaiting(diagramID)
        }
        waiting[diagramID] = WaitingWrite(url: url, latest: latest, onFailure: onFailure, timer: timer)
    }

    /// Awaits every scheduled write, so a caller that needs the trailing write to have happened
    /// doesn't have to guess at the timing.
    func flush() async {
        for write in Array(waiting.values) {
            await write.timer.value
        }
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
            if !Task.isCancelled { write.onFailure(error) }
        }
    }

    private func writeOffMainActor(_ diagram: GeneratedDiagram, to url: URL) async throws {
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
