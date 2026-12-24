import Logging

extension Server {
  /// Registers a toolkit tool in the MCP Swift SDK's tool registry.
  ///
  /// The tool is published through the SDK's `tools/list` handler and invoked through its
  /// `tools/call` handler, so it coexists with tools added through the SDK's own `addTool`
  /// overloads. The toolkit contributes the typed layer on top:
  ///
  /// 1. Arguments are converted to ``JSONValue``, then parsed and validated against
  ///    ``MCPTool/parameters``. Failures are formatted by `messaging` and returned inline, before
  ///    any task is created, so a task-capable client gets the `isError` result directly.
  /// 2. ``MCPTool/call(with:)`` runs with the validated ``MCPTool/Parameters``. Inside it,
  ///    ``ToolCallContext/current`` exposes the SDK's request/task context. The arguments are
  ///    parsed again inside the task body because ``MCPTool/Parameters`` is not `Sendable`.
  /// 3. For ``MCPToolWithStructuredOutput`` tools the structured output is validated against
  ///    ``MCPToolWithStructuredOutput/outputSchema`` before it is returned.
  ///
  /// Once the arguments are valid, the call runs through the SDK's task support: when the server is
  /// configured with `serveTasks(with:)`, the tool's ``MCPTool/execution`` decides whether clients
  /// may run it as a background task. Without task support the call runs inline with the request.
  ///
  /// The SDK reports omitted and empty `arguments` identically, so an empty payload that does not
  /// satisfy the schema is reported through ``ResponseMessaging/missingArguments(_:)``. The SDK also
  /// resolves unknown tool names itself, so ``ResponseMessaging/unknownTool(_:)`` is not used for
  /// tools registered this way. Errors other than `MCPError` and cancellation are reported through
  /// ``ResponseMessaging/toolThrew(_:)``.
  ///
  /// If you install your own `tools/list` or `tools/call` handler with `setHandler(for:_:)`, it
  /// overrides the registry. Delegate to `registeredTools` and `callRegisteredTool(_:context:)`
  /// from that handler to keep serving tools added here.
  ///
  /// ```swift
  /// let server = Server(name: "Example", version: "1.0.0")
  /// try await server.addTool(GreetingTool())
  /// ```
  ///
  /// - Parameters:
  ///   - tool: The tool to expose to MCP clients.
  ///   - messaging: The response messaging provider responsible for formatting toolkit-managed
  ///     responses. Defaults to ``DefaultResponseMessaging``.
  /// - Returns: A registration that removes the tool when `remove()` is called.
  /// - Throws: A ``JSONNumberLiteral/ConversionError`` if the tool's schema or metadata contains a
  ///   number that MCP cannot represent without changing its decimal value.
  /// - SeeAlso: https://modelcontextprotocol.io/specification/2025-11-25/server/tools
  @discardableResult
  public func addTool<T: MCPTool, M: ResponseMessaging>(
    _ tool: T,
    messaging: M = DefaultResponseMessaging()
  ) throws -> ToolRegistration {
    let definition = try tool.toTool()
    return addTool(definition) { arguments, context in
      // Reject invalid arguments before the SDK can turn the call into a task, so clients get the
      // `isError` result immediately.
      if case .rejected(let result) = tool.parseArguments(
        arguments,
        argumentsMayBeOmitted: true,
        messaging: messaging
      ) {
        return result
      }

      return try await context.runAsTask { taskContext in
        try await ToolCallContext.$current.withValue(taskContext) {
          try await tool.serveCall(
            arguments: arguments,
            argumentsMayBeOmitted: true,
            messaging: messaging
          )
        }
      }
    }
  }

  /// Registers the provided tools with the MCP server.
  ///
  /// Tools that cannot be converted to an MCP definition, for example because their schema contains
  /// a number MCP cannot represent exactly, are skipped and reported through `swift-log`.
  ///
  /// - Parameters:
  ///   - tools: The collection of tools that should be surfaced to MCP clients.
  ///   - messaging: The response messaging provider responsible for formatting toolkit-managed
  ///     responses. Defaults to ``DefaultResponseMessaging``.
  @available(
    *,
    deprecated,
    message:
      "Use 'try await addTool(_:messaging:)' for each tool. register(tools:) now delegates to the SDK's tool registry and cannot report conversion failures."
  )
  public func register<M: ResponseMessaging>(
    tools: [any MCPTool],
    messaging: M = DefaultResponseMessaging()
  ) async {
    let logger = Logger(label: "MCPToolkit")
    for tool in tools {
      do {
        try addTool(tool, messaging: messaging)
      } catch {
        logger.error(
          "Skipping tool that could not be converted to an MCP definition",
          metadata: ["tool": "\(tool.name)", "error": "\(error)"]
        )
      }
    }
  }
}
