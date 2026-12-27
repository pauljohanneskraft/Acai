import SwiftUI

/// Preference key for collecting measured sizes of UML class box views.
struct NodeSizePreferenceKey: PreferenceKey {
    /// A new `pass` makes SwiftUI report the sizes again even though none of them changed.
    struct Measurements: Equatable {
        var pass = 0
        var sizes: [String: CGSize] = [:]
    }

    static let defaultValue = Measurements()

    static func reduce(value: inout Measurements, nextValue: () -> Measurements) {
        let next = nextValue()
        value.pass = max(value.pass, next.pass)
        value.sizes.merge(next.sizes, uniquingKeysWith: { $1 })
    }
}
