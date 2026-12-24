import MCPToolkit

/// Connects a client that runs task-eligible tools as tasks to `server` for the duration of `body`.
///
/// Call `server.serveTasks(with:)` and register tools before using this helper.
func withTaskCapableClient<Result>(
  to server: Server,
  _ body: (Client, Server) async throws -> Result
) async throws -> Result {
  let (clientTransport, serverTransport) = InMemoryTransport.makePair()
  try await server.start(transport: serverTransport)
  let client = Client(
    name: "Task Client",
    version: "1.0.0",
    configuration: [
      .tasks(
        minimumPollInterval: .milliseconds(10),
        augmentation: .whenSupported,
        requestedTimeToLive: .seconds(60)
      )
    ]
  )
  do {
    _ = try await client.connect(transport: clientTransport)
    let result = try await body(client, server)
    await client.disconnect()
    await server.stop()
    return result
  } catch {
    await client.disconnect()
    await server.stop()
    throw error
  }
}

/// Connects a ``Client`` to `server` over an in-memory transport for the duration of `body`.
///
/// Register tools and resources on `server` before calling this helper.
func withConnectedClient<Result>(
  to server: Server = Server(name: "Test Server", version: "1.0.0"),
  _ body: (Client, Server) async throws -> Result
) async throws -> Result {
  let (clientTransport, serverTransport) = InMemoryTransport.makePair()
  try await server.start(transport: serverTransport)
  let client = Client(name: "Test Client", version: "1.0.0")
  do {
    _ = try await client.connect(transport: clientTransport)
    let result = try await body(client, server)
    await client.disconnect()
    await server.stop()
    return result
  } catch {
    await client.disconnect()
    await server.stop()
    throw error
  }
}
