import ArgumentParser
import AcaiDiagram

/// `--notation`: a diagram's text notation, as distinct from `--format`'s human-or-JSON report shape.
enum NotationOption: String, ExpressibleByArgument, CaseIterable {
    case dot
    case mermaid

    var diagramFormat: DiagramFormat {
        switch self {
        case .dot:
            return .dot
        case .mermaid:
            return .mermaid
        }
    }
}
