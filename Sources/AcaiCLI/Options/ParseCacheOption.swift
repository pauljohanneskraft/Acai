import ArgumentParser
import AcaiCore

struct ParseCacheOption: ParsableArguments {
    @Flag(name: .long, help: ArgumentHelp(
        "Reuse unchanged files' parses from the store shared with the app and the MCP server, and add"
        + " new ones to it, when analyzing a source directory (default: nothing is read or written there)."))
    var cache = false

    var store: FragmentStore? { cache ? .standard : nil }
}
