import Foundation
import MCPToolkit
import Testing

private struct MinimalResponseMessaging: ResponseMessaging {
  func unknownTool(_ context: ResponseMessagingUnknownToolContext) -> CallTool.Result {
    DefaultResponseMessaging().unknownTool(context)
  }

  func missingArguments(_ context: ResponseMessagingMissingArgumentsContext) -> CallTool.Result {
    DefaultResponseMessaging().missingArguments(context)
  }

  func toolThrew(_ context: ResponseMessagingToolErrorContext) -> CallTool.Result {
    DefaultResponseMessaging().toolThrew(context)
  }

  func parsingFailed(_ context: ResponseMessagingParsingFailedContext) -> CallTool.Result {
    DefaultResponseMessaging().parsingFailed(context)
  }

  func validationFailed(_ context: ResponseMessagingValidationFailedContext) -> CallTool.Result {
    DefaultResponseMessaging().validationFailed(context)
  }

  func parsingAndValidationFailed(
    _ context: ResponseMessagingParsingAndValidationFailedContext
  ) -> CallTool.Result {
    DefaultResponseMessaging().parsingAndValidationFailed(context)
  }

  func unexpectedError(_ context: ResponseMessagingUnexpectedErrorContext) -> CallTool.Result {
    DefaultResponseMessaging().unexpectedError(context)
  }
}

@Suite("Response messaging customization")
struct ResponseMessagingTests {
  @Test("Default messaging mirrors legacy strings")
  func defaultMessagingMatchesLegacyBehaviour() {
    let messaging = DefaultResponseMessaging()

    let unknown = messaging.unknownTool(.init(requestedName: "mystery"))
    #expect(unknown.isError == true)
    #expect(unknown.content == [.text("Unknown tool: mystery")])

    let missingArguments = messaging.missingArguments(.init(toolName: "addition"))
    #expect(missingArguments.content == [.text("Missing arguments for tool addition")])
  }

  @Test("call(arguments:) surfaces override for parsing failures")
  func callUsesCustomParsingMessaging() async throws {
    let messaging = ResponseMessagingFactory.defaultWithOverrides { overrides in
      overrides.parsingFailed = { context in
        #expect(context.toolName == "addition")
        #expect(!context.issues.isEmpty)
        return .init(
          content: [.text("Custom parse failure for \(context.toolName)")],
          isError: true
        )
      }
      overrides.parsingAndValidationFailed = { context in
        #expect(context.toolName == "addition")
        #expect(!context.parseIssues.isEmpty)
        return .init(
          content: [.text("Custom parse failure for \(context.toolName)")],
          isError: true
        )
      }
    }

    let result = try await AdditionTool().call(
      arguments: [
        "left": .int(1),
        "right": .string("not-a-number"),
      ],
      messaging: messaging
    )

    #expect(result.isError == true)
    #expect(result.content == [.text("Custom parse failure for addition")])
  }

  @Test("Server.addTool uses custom messaging for toolkit errors")
  func serverUsesCustomMessaging() async throws {
    let server = Server(name: "Messaging Server", version: "1.0.0")
    let tool = AdditionTool()

    let messaging = ResponseMessagingFactory.defaultWithOverrides { overrides in
      overrides.missingArguments = { context in
        #expect(context.toolName == tool.name)
        return .init(
          content: [.text("Provide args for \(context.toolName)!")],
          isError: true
        )
      }
    }

    try await server.addTool(tool, messaging: messaging)

    try await withConnectedClient(to: server) { client, _ in
      let result = try await client.callTool(name: tool.name)

      #expect(result.isError == true)
      #expect(result.content == [.text("Provide args for addition!")])
    }
  }

  @Test("Structured output messaging has a default implementation")
  func structuredOutputMessagingDefaultKeepsCustomConformersSourceCompatible() {
    let result = MinimalResponseMessaging().structuredOutputInvalid(
      .init(
        toolName: "structured",
        issue: .parsingFailed([])
      )
    )

    #expect(result.isError == true)
  }
}
