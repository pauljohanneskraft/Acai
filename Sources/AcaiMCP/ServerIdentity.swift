import MCP
import AcaiCore

/// What the server reports to `initialize`: its name, its release version, and the instruction block
/// an agent reads when deciding which `acai_*` tool to reach for.
struct ServerIdentity: Sendable {
    let name = "acai"
    let version = AcaiConstants.standard.toolVersion
    let instructions = """
        Read-only code-structure analysis over eight languages. Reach for these when reasoning about \
        an unfamiliar or large codebase: acai_analyze to index a project (set health to check the parse \
        is trustworthy before relying on the rest), then acai_metrics for the raw numbers and \
        acai_quality to find architectural debt, god classes, and code smells (or gate a rules file). \
        acai_callgraph reports method-level metrics, cycles, or dead code; acai_dependents gauges whether \
        a change is safe; acai_inspect locates types, members, and enums. Every result carries file:line \
        jump targets.
        """

    var server: Server {
        Server(
            name: name,
            version: version,
            instructions: instructions,
            capabilities: .init(tools: .init(listChanged: false)))
    }
}
