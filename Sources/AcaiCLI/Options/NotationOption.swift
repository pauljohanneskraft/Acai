import ArgumentParser
import AcaiDiagram

/// `--notation`: which text notation a diagram is written in, as distinct from `--format`, which
/// chooses between a human report and JSON.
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
