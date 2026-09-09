import Foundation
import FlowCore
import MCP

// `flow-mcp` speaks MCP over stdio. Two callers use it: the user's own Claude
// Code session, and the session Flow.app spawns to answer comments. Both talk
// to the same files under FlowPaths.root.

try? FlowPaths.default.createDirectories()

let server = Server(
    name: "flow",
    version: "0.1.0",
    capabilities: .init(tools: .init(listChanged: false))
)

await server.withMethodHandler(ListTools.self) { _ in
    .init(tools: FlowTools.all)
}

await server.withMethodHandler(CallTool.self) { params in
    FlowTools.call(name: params.name, arguments: params.arguments)
}

let transport = StdioTransport()
try await server.start(transport: transport)
await server.waitUntilCompleted()
