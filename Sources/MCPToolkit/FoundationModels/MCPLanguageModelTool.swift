#if canImport(FoundationModels)
  import Foundation
  import FoundationModels

  /// Exposes an ``MCPTool`` to an on-device `LanguageModelSession`.
  ///
  /// The wrapper reuses the tool's JSON Schema for the model's guided generation and runs the same
  /// pipeline that `Server.addTool(_:messaging:)` uses: the arguments the model generated are
  /// parsed and validated against ``MCPTool/parameters`` before ``MCPTool/call(with:)`` runs, and
  /// validation failures are returned to the model as text so it can correct the call.
  ///
  /// ```swift
  /// let session = LanguageModelSession(
  ///   tools: [try GreetingTool().languageModelTool()],
  ///   instructions: "Greet people by name."
  /// )
  /// let response = try await session.respond(to: "Say hello to Ada")
  /// ```
  ///
  /// The model is only constrained by the subset of the schema that a generation schema can
  /// express; see ``FoundationModels/GenerationSchema/init(schema:name:)``. Constraints such as
  /// `pattern` or `minLength` are still enforced, but only when the generated arguments are
  /// validated, which surfaces as an error result rather than a prevented generation.
  ///
  /// The result is returned to the model as text: text blocks joined with blank lines, a line such
  /// as `[image: image/png]` for each non-text block, or the JSON of `structuredContent` when there
  /// is no text. A result with `isError` is prefixed with `"Error: "`.
  ///
  /// `ToolCallContext/current` is `nil` while the tool runs this way, since no MCP request is
  /// involved.
  ///
  /// > Note: `MCPToolkit` re-exports the MCP module, so `Tool` is ambiguous in files that also
  /// > import `FoundationModels`. Write `MCP.Tool` or `FoundationModels.Tool` to disambiguate.
  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  @available(tvOS, unavailable)
  public struct MCPLanguageModelTool<Base: MCPTool>: FoundationModels.Tool {
    /// The arguments the model generates: an object that follows ``parameters``.
    public typealias Arguments = GeneratedContent
    /// The result of the call, as text for the model.
    public typealias Output = String

    /// The wrapped toolkit tool.
    public let base: Base
    /// The tool's input schema, as a generation schema.
    public let parameters: GenerationSchema

    private let messaging: any ResponseMessaging

    /// The tool's name.
    public var name: String { base.name }

    /// The tool's description, or its annotation title when it has none.
    public var description: String {
      base.description ?? base.annotations.title ?? ""
    }

    /// Wraps `tool` for a `LanguageModelSession`.
    ///
    /// - Parameters:
    ///   - tool: The toolkit tool to expose.
    ///   - messaging: The response messaging provider that formats validation failures and errors
    ///     for the model. Defaults to ``DefaultResponseMessaging``.
    /// - Throws: An error if the tool's input schema cannot be converted to a generation schema;
    ///   see ``FoundationModels/GenerationSchema/init(schema:name:)``.
    public init(
      _ tool: Base,
      messaging: some ResponseMessaging = DefaultResponseMessaging()
    ) throws {
      self.base = tool
      self.parameters = try GenerationSchema(schema: tool.parameters, name: tool.name)
      self.messaging = messaging
    }

    /// Validates the generated arguments and runs the tool.
    ///
    /// - Parameter arguments: The generated arguments object matching ``parameters``.
    /// - Returns: The tool result formatted as text for the model.
    /// - Throws: `MCPError.invalidParams(_:)` when `arguments` is not an object, or an `MCPError`
    ///   or cancellation error raised while the tool runs.
    public func call(arguments: GeneratedContent) async throws -> String {
      guard case .object(let object) = Value(arguments) else {
        throw MCPError.invalidParams("The arguments of tool \(base.name) must be an object")
      }
      let result = try await base.serveCall(
        arguments: object,
        argumentsMayBeOmitted: false,
        messaging: messaging
      )
      return Self.text(of: result)
    }

    static func text(of result: CallTool.Result) -> String {
      var texts: [String] = []
      var others: [String] = []
      for content in result.content {
        switch content {
        case .text(let text, _, _):
          texts.append(text)
        case .image(_, let mimeType, _, _):
          others.append("[image: \(mimeType)]")
        case .audio(_, let mimeType, _, _):
          others.append("[audio: \(mimeType)]")
        case .resource(let resource, _, _):
          if case .text(let text) = resource.body {
            texts.append(text)
          } else {
            others.append("[resource: \(resource.uri)]")
          }
        case .resourceLink(let resource):
          others.append("[resource: \(resource.uri)]")
        case .unknown(let type, _):
          others.append("[\(type)]")
        }
      }
      if texts.isEmpty, let structured = result.structuredContent {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(structured) {
          texts.append(String(decoding: data, as: UTF8.self))
        }
      }
      var parts = texts
      if !others.isEmpty { parts.append(others.joined(separator: "\n")) }
      let body = parts.joined(separator: "\n\n")
      if result.isError {
        return body.isEmpty ? "Error: Tool call failed." : "Error: \(body)"
      }
      return body
    }
  }

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  @available(tvOS, unavailable)
  extension MCPTool {
    /// Wraps this tool for a FoundationModels `LanguageModelSession`.
    ///
    /// - Parameter messaging: The response messaging provider that formats validation failures and
    ///   errors for the model. Defaults to ``DefaultResponseMessaging``.
    /// - Returns: A `FoundationModels.Tool` backed by this tool.
    /// - Throws: An error if the tool's input schema cannot be converted to a generation schema.
    /// - SeeAlso: ``MCPLanguageModelTool``
    public func languageModelTool(
      messaging: some ResponseMessaging = DefaultResponseMessaging()
    ) throws -> MCPLanguageModelTool<Self> {
      try MCPLanguageModelTool(self, messaging: messaging)
    }
  }
#endif
