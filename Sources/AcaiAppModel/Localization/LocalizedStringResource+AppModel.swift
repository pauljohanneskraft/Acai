#if canImport(Darwin)
import Foundation

extension LocalizedStringResource {
    /// Binds `Bundle.module`, as `AcaiApp`'s `.app(_:)` does; a bare key would look in the app's own bundle.
    static func appModel( // swiftlint:disable:this static_function
        _ key: String.LocalizationValue
    ) -> LocalizedStringResource {
        LocalizedStringResource(key, table: "Localizable", bundle: .atURL(Bundle.module.bundleURL))
    }
}
#endif
