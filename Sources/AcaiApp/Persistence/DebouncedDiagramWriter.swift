import Foundation

/// Persists generated diagrams, coalescing a burst of saves for the same diagram into a single
/// trailing-edge write performed off the main actor.
///
/// Stepping through search matches recentres the canvas on every match, so the canvas transform is
/// saved as fast as the user can hold a key down — each save a synchronous JSON encode plus an
/// atomic file write, which on a large diagram is enough to stutter the pan animation.
@MainActor
final class DebouncedDiagramWriter {
    private let debounce: TrailingDebounce
    private let writer: any StoreWriting

    init(debounce: Duration, writer: any StoreWriting) {
        self.debounce = TrailingDebounce(delay: debounce)
        self.writer = writer
    }

    /// Writes on the spot, dropping any debounced write for the same diagram that is still waiting
    /// out its timer, so an older snapshot doesn't land on top of this one.
    func writeNow(_ diagram: GeneratedDiagram, to url: URL) throws {
        debounce.cancel(diagram.id)
        try writer.write(diagram, to: url)
    }

    /// Schedules a trailing-edge write. `latest` is read when the timer fires rather than captured
    /// now, so whatever the burst ended on is what reaches disk.
    func schedule(
        _ diagramID: UUID,
        to url: URL,
        latest: @escaping @MainActor () -> GeneratedDiagram?,
        onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        debounce.schedule(diagramID) { [writer] in
            guard let diagram = latest() else { return }
            do {
                try await Task.detached(priority: .utility) { try writer.write(diagram, to: url) }.value
            } catch {
                onFailure(error)
            }
        }
    }

    /// Awaits every scheduled write, so a caller that needs the trailing write to have happened
    /// doesn't have to guess at the timing.
    func flush() async {
        await debounce.flush()
    }
}
