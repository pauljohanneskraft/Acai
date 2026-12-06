import ArgumentParser
import Foundation
import AcaiCore
import Yams

@main
struct AcaiCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "acai",
        abstract: "UML diagram generator from source code",
        version: AcaiConstants.standard.toolVersion,
        subcommands: subcommandList
    )

    private static var subcommandList: [any ParsableCommand.Type] {
        var commands: [any ParsableCommand.Type] = [
            Analyze.self, Store.self, List.self, Diagram.self, Metrics.self, Diff.self,
            Quality.self, Rules.self, Inspect.self, CallGraph.self, Dependents.self
        ]
        // `image` and `atlas` render via SwiftUI's ImageRenderer (AcaiRender) and `hotspots` walks
        // git history via libgit2 (AcaiGit); all three are linked into the CLI on macOS only.
        #if os(macOS)
        commands.append(Image.self)
        commands.append(Atlas.self)
        commands.append(Hotspots.self)
        #endif
        return commands
    }
}
