/// Gives a running ``MCPTool`` access to the MCP Swift SDK's context for the current `tools/call`.
///
/// Tools registered with `Server.addTool(_:messaging:)` run inside the SDK's task machinery, so a
/// tool can report progress, ask the client for input, or inspect the request. The context is
/// exposed as a task-local value, which keeps the existing ``MCPTool/call(with:)`` signature
/// unchanged:
///
/// ```swift
/// func call(with arguments: Parameters) async throws(ToolError) -> Content {
///   try? await ToolCallContext.current?.reportProgress(0.5, total: 1, message: "Halfway")
///   return "Done"
/// }
/// ```
///
/// ``current`` is `nil` when a tool is invoked outside a server request, such as when
/// `call(arguments:messaging:)` is called directly or the tool runs as a Foundation Models tool.
public enum ToolCallContext {
  /// The SDK context for the `tools/call` request that is currently running the tool.
  ///
  /// ``TaskContext/isTask`` is `true` when the client runs the call as a task. Otherwise the call
  /// runs inline with the request and ``TaskContext/taskID`` is `nil`. Either way,
  /// ``TaskContext/handlerContext`` exposes the request's client info and capabilities.
  @TaskLocal public static var current: TaskContext?
}
