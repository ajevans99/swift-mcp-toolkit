import ArgumentParser
import MCP
import MCPToolkit
import Vapor

@main
struct MCPToolkitExampleCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Run the MCPToolKit example MCP server over stdio or HTTP."
  )

  enum TransportKind: String, Codable, ExpressibleByArgument {
    case stdio
    case http
  }

  @ArgumentParser.Option(
    name: [.short, .long],
    help: "Transport to use: stdio or http."
  )
  var transport: TransportKind = .stdio

  @ArgumentParser.Option(
    name: .long,
    help: "Hostname to bind when using the HTTP transport."
  )
  var host: String = "127.0.0.1"

  @ArgumentParser.Option(
    name: .long,
    help: "Port to bind when using the HTTP transport."
  )
  var port: Int = 8080

  @ArgumentParser.Option(
    name: .long,
    help: "HTTP endpoint path for the MCP stream."
  )
  var endpoint: String = "/mcp"

  func run() async throws {
    switch transport {
    case .stdio:
      try await runStdio()
    case .http:
      try await runHTTP()
    }
  }

  private func runStdio() async throws {
    let server = try await makeMCPServer()
    try await server.start(transport: StdioTransport())
    try await server.waitUntilFinished()
  }

  private func runHTTP() async throws {
    let executable = ProcessInfo.processInfo.arguments.first ?? "OpenAIAppsServer"

    var env = try Environment.detect(arguments: [executable])
    try LoggingSystem.bootstrap(from: &env)

    let app = try await Application.make(env)
    app.logger.logLevel = .debug
    app.http.server.configuration.hostname = host
    app.http.server.configuration.port = port

    app.middleware.use(ErrorMiddleware.default(environment: app.environment))

    let cleanup: @Sendable () async -> Void = {
      try? await app.asyncShutdown()
    }

    app.get("health") { req async throws -> String in
      "MCPToolKit example MCP server is running. Connect your MCP client to the /mcp endpoint."
    }

    let components = makePathComponents(from: endpoint)

    let router = MCPHTTPRouter { try await makeMCPServer() }
    try await router.start()

    app.on(.POST, components, body: .collect(maxSize: "1mb")) { request async -> Vapor.Response in
      await router.handle(request)
    }

    for method in [HTTPMethod.GET, .DELETE] {
      app.on(method, components) { request async -> Vapor.Response in
        await router.handle(request)
      }
    }

    do {
      try await app.execute()
    } catch {
      app.logger.error("Error occurred while running HTTP server: \(error)")
      await cleanup()
      throw error
    }

    await cleanup()
  }
}

private func makePathComponents(from endpoint: String) -> [PathComponent] {
  endpoint.split(separator: "/").filter { !$0.isEmpty }.map { .constant(String($0)) }
}
