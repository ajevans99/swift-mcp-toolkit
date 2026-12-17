import MCPToolkit

func makeMCPServer() async throws -> Server {
  let server = Server(name: "MCPToolkit Example Server", version: "0.2.0")

  try await server.addTool(GreetingTool())
  try await server.addTool(MathTool())
  try await server.addTool(WeatherTool())
  try await server.addTool(StockQuoteTool())

  return server
}
