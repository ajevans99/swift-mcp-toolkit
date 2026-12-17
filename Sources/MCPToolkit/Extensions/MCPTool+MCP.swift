import JSONSchema
import JSONSchemaBuilder
import MCP
import OrderedCollections

extension MCPTool {
  /// Converts raw MCP argument values into the strongly typed ``MCPTool/Parameters`` payload.
  ///
  /// This helper is invoked by `Server.addTool(_:messaging:)` to:
  /// 1. Transform the `[String: MCP.Value]` arguments from `swift-sdk` into ``JSONValue``.
  /// 2. Parse and validate them against the tool's declared schema.
  /// 3. Forward the confirmed payload into ``MCPTool/call(with:)``.
  ///
  /// Any parsing or validation problems are routed through the provided ``ResponseMessaging``
  /// implementation, allowing callers to customize every surface returned to the model.
  ///
  /// - Parameters:
  ///   - arguments: The raw JSON-like dictionary the MCP client provided.
  ///   - messaging: The response messaging provider that should format any failures. Defaults to
  ///     ``DefaultResponseMessaging`` to preserve the toolkit's existing behaviour.
  /// - Returns: Either a successful tool result or an error response describing validation issues.
  /// - Throws: Rethrows errors from result construction, including numeric metadata conversion.
  /// - SeeAlso: https://modelcontextprotocol.io/specification/2025-11-25/server/tools#calling-tools
  public func call<M: ResponseMessaging>(
    arguments: [String: MCP.Value],
    messaging: M = DefaultResponseMessaging()
  ) async throws -> CallTool.Result {
    try await performCall(arguments: arguments, argumentsMayBeOmitted: false, messaging: messaging)
  }

  /// Runs the toolkit pipeline for a `tools/call` request.
  ///
  /// The SDK hands registered tools an empty dictionary for both omitted and empty `arguments`, so
  /// `argumentsMayBeOmitted` routes an empty payload that fails the schema to
  /// ``ResponseMessaging/missingArguments(_:)``.
  func performCall<M: ResponseMessaging>(
    arguments: [String: MCP.Value],
    argumentsMayBeOmitted: Bool,
    messaging: M
  ) async throws -> CallTool.Result {
    let params: Parameters
    let reportsMissingArguments = argumentsMayBeOmitted && arguments.isEmpty
    do {
      let object = try OrderedDictionary(
        uniqueKeysWithValues: arguments.map { ($0.key, try JSONValue(value: $0.value)) }
      )
      params = try parameters.parseAndValidate(.object(object))
    } catch ParseAndValidateIssue.parsingFailed(let parseIssues) {
      if reportsMissingArguments {
        return messaging.missingArguments(.init(toolName: name))
      }
      return messaging.parsingFailed(
        .init(toolName: name, issues: parseIssues)
      )
    } catch ParseAndValidateIssue.validationFailed(let validationResult) {
      if reportsMissingArguments {
        return messaging.missingArguments(.init(toolName: name))
      }
      return messaging.validationFailed(
        .init(toolName: name, result: validationResult)
      )
    } catch ParseAndValidateIssue.parsingAndValidationFailed(let parseErrors, let validationResult)
    {
      if reportsMissingArguments {
        return messaging.missingArguments(.init(toolName: name))
      }
      return messaging.parsingAndValidationFailed(
        .init(
          toolName: name,
          parseIssues: parseErrors,
          validationResult: validationResult
        )
      )
    } catch {
      return messaging.unexpectedError(
        .init(toolName: name, error: error)
      )
    }
    let result = try await callToolResult(with: params)
    if let structuredTool = self as? any MCPToolWithStructuredOutput {
      return structuredTool.validateStructuredOutputResult(
        result,
        messaging: messaging
      )
    }
    return result
  }

  /// Runs ``performCall(arguments:argumentsMayBeOmitted:messaging:)`` and reports unexpected errors
  /// through ``ResponseMessaging/toolThrew(_:)``.
  ///
  /// `MCPError` and cancellation are rethrown so the SDK can return protocol errors and honour
  /// `notifications/cancelled`.
  func serveCall<M: ResponseMessaging>(
    arguments: [String: MCP.Value],
    argumentsMayBeOmitted: Bool,
    messaging: M
  ) async throws -> CallTool.Result {
    do {
      return try await performCall(
        arguments: arguments,
        argumentsMayBeOmitted: argumentsMayBeOmitted,
        messaging: messaging
      )
    } catch let error as MCPError {
      throw error
    } catch let error as CancellationError {
      throw error
    } catch  where Task.isCancelled {
      throw CancellationError()
    } catch {
      return messaging.toolThrew(.init(toolName: name, error: error))
    }
  }
}

extension MCPTool {
  /// Creates the `swift-sdk` representation of the tool for `tools/list` responses.
  ///
  /// - Returns: A configured ``MCP/Tool`` populated with the tool's metadata and JSON Schema.
  /// - Throws: A ``JSONNumberLiteral/ConversionError`` if schema or metadata numbers cannot
  ///   be represented by MCP without changing their decimal value.
  /// - SeeAlso: https://modelcontextprotocol.io/specification/2025-11-25/server/tools#listing-tools
  public func toTool() throws -> Tool {
    let outputSchemaValue: MCP.Value?
    if let structuredTool = self as? any MCPToolWithStructuredOutput {
      outputSchemaValue = try MCP.Value(schemaValue: structuredTool.outputSchemaValue)
    } else {
      outputSchemaValue = nil
    }
    return try Tool(
      name: name,
      description: description,
      inputSchema: .init(schemaValue: parameters.schemaValue),
      annotations: annotations,
      outputSchema: outputSchemaValue,
      execution: execution,
      meta: meta.metadata
    )
  }
}
