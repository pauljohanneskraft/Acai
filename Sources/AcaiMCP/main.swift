import MCP

let registry = ToolRegistry.standard
let server = ServerIdentity().server

await registry.registerHandlers(on: server)

let transport = StdioTransport()
try await server.start(transport: transport)
try await server.waitUntilFinished()
