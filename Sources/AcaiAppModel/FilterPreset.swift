import Foundation
import AcaiQuality

public struct FilterPreset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID = UUID()
    public var name: String
    public var selector: AcaiQuality.Selector?
    public var fileFilter: FileFilter?

    public init(
        id: UUID = UUID(), name: String, selector: AcaiQuality.Selector? = nil, fileFilter: FileFilter? = nil
    ) {
        self.id = id
        self.name = name
        self.selector = selector
        self.fileFilter = fileFilter
    }
}

public struct FilterPresetList: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 1

    public var formatVersion = Self.currentFormatVersion
    public var presets: [FilterPreset] = []

    public init() {}

    public mutating func addPreset(name: String, selector: AcaiQuality.Selector?, fileFilter: FileFilter? = nil) {
        presets.append(FilterPreset(name: name, selector: selector, fileFilter: fileFilter))
    }

    /// No-op when `id` isn't in the list, so a rename that raced a delete never resurrects the preset.
    public mutating func rename(_ id: UUID, to name: String) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[index].name = name
    }

    public mutating func remove(_ id: UUID) {
        presets.removeAll { $0.id == id }
    }
}
