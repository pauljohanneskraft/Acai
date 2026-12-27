import Combine
import Foundation
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class MemoryPressureSource {
    private let events = PassthroughSubject<Void, Never>()
    private var systemObservation: AnyCancellable?

    init(observesSystem: Bool = true) {
        guard observesSystem else { return }
        #if os(macOS)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated { self.post() }
        }
        source.activate()
        systemObservation = AnyCancellable { source.cancel() }
        #else
        systemObservation = NotificationCenter.default
            .publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.post() }
            }
        #endif
    }

    func post() {
        events.send()
    }

    func observe(_ purge: @escaping @MainActor () -> Void) -> AnyCancellable {
        events.sink { MainActor.assumeIsolated { purge() } }
    }
}
