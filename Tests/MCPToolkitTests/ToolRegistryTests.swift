import Foundation
import MCPToolkit
import Testing

private struct PingTool: MCPTool {
  let name = "ping"

  var parameters: some JSONSchemaComponent<Void> { JSONObject {} }

  func call(with arguments: Void) async throws(ToolError) -> Content {
    "pong"
  }
}

private struct BoomError: Error {}

private struct BoomTool: MCPTool {
  let name = "boom"
  let error: any Error

  var parameters: some JSONSchemaComponent<Void> { JSONObject {} }

  func call(with arguments: Void) async throws(ToolError) -> Content {
    "unreachable"
  }

  func callToolResult(with arguments: Void) async throws -> CallTool.Result {
    throw error
  }
}

private struct ContextTool: MCPTool {
  let name = "context"
  var execution: Tool.Execution? { .taskOptional }

  var parameters: some JSONSchemaComponent<Void> { JSONObject {} }

  func call(with arguments: Void) async throws(ToolError) -> Content {
    let message =
      ToolCallContext.current.map {
        "isTask=\($0.isTask) client=\($0.handlerContext.clientInfo?.name ?? "none")"
      } ?? "no context"
    ToolContentItem(text: message)
  }
}

private struct BoundedOutputTool: MCPToolWithStructuredOutput {
  let name = "bounded"
  let result: Int

  var parameters: some JSONSchemaComponent<Void> { JSONObject {} }
  var outputSchema: some JSONSchemaComponent<Int> { JSONInteger().minimum(10) }

  func produceOutput(with arguments: Void) async throws(ToolError) -> Int { result }
}

private func text(of result: CallTool.Result) -> String {
  result.content.compactMap(\.textValue).joined(separator: "\n")
}

@Suite("Server.addTool registry")
struct ToolRegistryTests {
  @Test("Registered tools are listed with their schema and metadata")
  func listsToolkitTools() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    let tool = AdditionTool()
    try await server.addTool(tool)

    try await withConnectedClient(to: server) { client, _ in
      let listed = try await client.listTools().tools
      let registered = try #require(listed.first)

      #expect(listed.count == 1)
      #expect(registered.name == tool.name)
      #expect(registered.description == tool.description)
      #expect(registered.inputSchema.objectValue?["type"] == .string("object"))
      #expect(registered.annotations.isEmpty)
      #expect(registered.execution == nil)
    }
  }

  @Test("tools/call validates arguments and runs the tool")
  func callsToolkitTools() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(AdditionTool())

    try await withConnectedClient(to: server) { client, _ in
      let sum = try await client.callTool(name: "addition", arguments: ["left": 2, "right": 3])
      #expect(sum.isError != true)
      #expect(sum.content == [.text("5")])
    }
  }

  @Test("Validation failures are returned as error results")
  func validationFailuresAreErrorResults() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(AdditionTool())

    try await withConnectedClient(to: server) { client, _ in
      let result = try await client.callTool(
        name: "addition",
        arguments: ["left": 2, "right": "three"]
      )
      #expect(result.isError == true)
      #expect(text(of: result).contains("Arguments for tool addition failed"))
    }
  }

  @Test("Omitted or empty arguments use missingArguments messaging")
  func missingArgumentsMessaging() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(AdditionTool())
    try await server.addTool(PingTool())

    try await withConnectedClient(to: server) { client, _ in
      let omitted = try await client.callTool(name: "addition")
      #expect(omitted.isError == true)
      #expect(omitted.content == [.text("Missing arguments for tool addition")])

      let empty = try await client.callTool(name: "addition", arguments: [:])
      #expect(empty.content == [.text("Missing arguments for tool addition")])

      let partial = try await client.callTool(name: "addition", arguments: ["left": 1])
      #expect(text(of: partial).contains("failed parsing and validation"))

      let noArguments = try await client.callTool(name: "ping")
      #expect(noArguments.isError != true)
      #expect(noArguments.content == [.text("pong")])
    }
  }

  @Test("Unexpected errors use toolThrew messaging; MCPError and cancellation are rethrown")
  func errorPolicy() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(BoomTool(error: BoomError()))

    let protocolServer = Server(name: "Protocol Server", version: "1.0.0")
    try await protocolServer.addTool(BoomTool(error: MCPError.invalidParams("rejected")))

    try await withConnectedClient(to: server) { client, _ in
      let result = try await client.callTool(name: "boom")
      #expect(result.isError == true)
      #expect(text(of: result).contains("Error occurred while calling tool boom"))
    }

    try await withConnectedClient(to: protocolServer) { client, _ in
      _ = await #expect(throws: MCPError.self) {
        _ = try await client.callTool(name: "boom")
      }
    }
  }

  @Test("Structured output is published and returned")
  func structuredOutput() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(StructuredToolType())

    try await withConnectedClient(to: server) { client, _ in
      let listed = try await client.listTools().tools
      let doubler = try #require(listed.first { $0.name == "structured_tool" })
      #expect(
        doubler.outputSchema?.objectValue?["required"]?.arrayValue?.contains(.string("doubled"))
          == true
      )

      let result = try await client.callTool(name: "structured_tool", arguments: ["value": 4])
      #expect(result.structuredContent?.objectValue?["doubled"] == .int(8))
      #expect(result.meta?["computation"] == .string("simple"))
    }
  }

  @Test("Structured output that violates its schema becomes an error result")
  func invalidStructuredOutput() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(BoundedOutputTool(result: 5))

    try await withConnectedClient(to: server) { client, _ in
      let result = try await client.callTool(name: "bounded", arguments: [:])
      #expect(result.isError == true)
      #expect(text(of: result).contains("Structured output for tool bounded failed"))
    }
  }

  @Test("Toolkit tools coexist with plain SDK tools and can be removed")
  func coexistsWithSDKTools() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    let registration = try await server.addTool(PingTool())
    await server.addTool(Tool(name: "sdk_echo", description: "Echo")) { arguments, _ in
      .text(arguments["message"]?.stringValue ?? "")
    }

    try await withConnectedClient(to: server) { client, _ in
      let names = try await client.listTools().tools.map(\.name).sorted()
      #expect(names == ["ping", "sdk_echo"])

      let echoed = try await client.callTool(name: "sdk_echo", arguments: ["message": "hi"])
      #expect(echoed.content == [.text("hi")])

      await registration.remove()
      let remaining = try await client.listTools().tools.map(\.name)
      #expect(remaining == ["sdk_echo"])
    }
  }

  @Test("Unknown tools are reported by the SDK")
  func unknownTools() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(PingTool())

    try await withConnectedClient(to: server) { client, _ in
      do {
        let result = try await client.callTool(name: "missing")
        #expect(result.isError == true)
      } catch {
        #expect(error is MCPError)
      }
    }
  }

  @Test("execution is published and ToolCallContext is available inline")
  func contextIsAvailableInline() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    try await server.addTool(ContextTool())

    try await withConnectedClient(to: server) { client, server in
      // The SDK only puts `execution` on the wire for protocol revisions that define it.
      let registered = try #require(await server.registeredTools.first)
      #expect(registered.execution?.taskSupport == .optional)

      let result = try await client.callTool(name: "context")
      #expect(result.content == [.text("isTask=false client=Test Client")])
    }
  }

  @Test("Task-capable clients run toolkit tools as tasks")
  func contextIsAvailableInTasks() async throws {
    let server = Server(name: "Task Server", version: "1.0.0")
    await server.serveTasks(with: TaskManager())
    try await server.addTool(ContextTool())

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
      switch try await client.submitToolCall(name: "context") {
      case .task(let handle):
        let result = try await handle.result()
        #expect(result.content == [.text("isTask=true client=Task Client")])
      case .completed:
        Issue.record("Expected the tool to run as a task")
      }
    } catch {
      await client.disconnect()
      await server.stop()
      throw error
    }
    await client.disconnect()
    await server.stop()
  }

  @Test("ToolCallContext is nil outside a server request")
  func contextIsNilOutsideRequests() async throws {
    let result = try await ContextTool().call(arguments: [:])
    #expect(result.content == [.text("no context")])
  }

  @Test("Deprecated register(tools:) registers tools in the SDK registry")
  @available(*, deprecated)
  func deprecatedRegisterStillWorks() async throws {
    let server = Server(name: "Test Server", version: "1.0.0")
    await server.register(tools: [AdditionTool(), PingTool()])

    try await withConnectedClient(to: server) { client, _ in
      let names = try await client.listTools().tools.map(\.name).sorted()
      #expect(names == ["addition", "ping"])

      let result = try await client.callTool(name: "addition", arguments: ["left": 1, "right": 2])
      #expect(result.content == [.text("3")])
    }
  }
}
