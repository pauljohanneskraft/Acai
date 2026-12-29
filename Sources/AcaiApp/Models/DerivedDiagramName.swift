import Foundation

/// The default name of a diagram made from something else, stored in the language it was created in.
enum DerivedDiagramName {
    case copy(of: String)
    case selection(of: String)
    case cycle(through: String)

    var title: LocalizedStringResource {
        switch self {
        case .copy(let original):
            .app("DerivedDiagramName.Copy \(original)")
        case .selection(let original):
            .app("DerivedDiagramName.Selection \(original)")
        case .cycle(let members):
            .app("DerivedDiagramName.Cycle \(members)")
        }
    }

    var text: String { String(localized: title) }
}
