import Foundation

/// Locations in the checkout a source file belongs to, found from that file's own path.
public struct RepositoryPaths: Sendable {
    public let root: URL

    public init(filePath: String = #filePath) {
        var directory = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: directory.appendingPathComponent("Package.swift").path) {
            precondition(directory.pathComponents.count > 1, "no Package.swift above \(filePath)")
            directory.deleteLastPathComponent()
        }
        root = directory
    }

    public var examples: URL { root.appendingPathComponent("Examples") }

    public func testTarget(_ name: String) -> URL {
        root.appendingPathComponent("Tests").appendingPathComponent(name)
    }

    public func fixtures(for testTarget: String) -> URL {
        self.testTarget(testTarget).appendingPathComponent("Fixtures")
    }
}
