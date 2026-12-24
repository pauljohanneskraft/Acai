import Foundation

extension DecodingError {
    /// A concise one-line description: the decoder's explanation plus the coding path to the
    /// offending key, instead of the multi-line `Context(...)` dump of interpolating the error directly.
    public var readableDescription: String {
        switch self {
        case let .typeMismatch(_, context),
             let .valueNotFound(_, context),
             let .keyNotFound(_, context),
             let .dataCorrupted(context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? context.debugDescription : "\(context.debugDescription) (at '\(path)')"
        @unknown default:
            return localizedDescription
        }
    }
}
