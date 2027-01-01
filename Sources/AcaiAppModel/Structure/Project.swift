import Foundation

public struct Project: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID = UUID()
    public var title: String
    public var subtitle: String
    public var codebases: [Codebase] = []
    public var generatedDiagramIDs: [UUID] = []
    public var freeformDiagramIDs: [UUID] = []

    public init(
        id: UUID = UUID(), title: String, subtitle: String, codebases: [Codebase] = [],
        generatedDiagramIDs: [UUID] = [], freeformDiagramIDs: [UUID] = []
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.codebases = codebases
        self.generatedDiagramIDs = generatedDiagramIDs
        self.freeformDiagramIDs = freeformDiagramIDs
    }
}
