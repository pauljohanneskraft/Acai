import Foundation
#if canImport(MachO)
import MachO
#endif

/// The build of the running tool. Parser output can change between builds that share a
/// `toolVersion`, so the linked binary itself tells them apart.
public struct ToolBuild: Codable, Hashable, Sendable {
    public static let current = ToolBuild(imageContaining: #dsohandle, executable: Bundle.main.executableURL)

    public let identifier: String

    public init(identifier: String) {
        self.identifier = identifier
    }

    #if canImport(MachO)
    /// The UUID the linker derives from the image's content; the executable's own state when it has none.
    private init(imageContaining image: UnsafeRawPointer, executable: URL?) {
        let header = image.assumingMemoryBound(to: mach_header_64.self).pointee
        var command = image + MemoryLayout<mach_header_64>.size
        for _ in 0..<header.ncmds {
            let load = command.loadUnaligned(as: load_command.self)
            if load.cmd == UInt32(LC_UUID) {
                self.init(identifier: UUID(uuid: command.loadUnaligned(as: uuid_command.self).uuid).uuidString)
                return
            }
            command += Int(load.cmdsize)
        }
        self.init(toolVersion: AcaiConstants.standard.toolVersion, executable: executable)
    }
    #else
    /// Only a Mach-O image's build ID is read; elsewhere the executable's own state stands in for it.
    private init(imageContaining _: UnsafeRawPointer, executable: URL?) {
        self.init(toolVersion: AcaiConstants.standard.toolVersion, executable: executable)
    }
    #endif

    init(toolVersion: String, executable: URL?) {
        let attributes = executable?.resolvingSymlinksInPath().fileAttributes
        let modified = attributes.map { String($0.modified.timeIntervalSinceReferenceDate) } ?? "unknown"
        self.init(identifier: "\(toolVersion)-\(modified)-\(attributes?.size ?? 0)")
    }
}
