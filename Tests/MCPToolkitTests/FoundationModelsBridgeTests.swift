#if canImport(FoundationModels) && !os(tvOS)
  import Foundation
  import FoundationModels
  import MCPToolkit
  import Testing

  @Schemable
  enum ForecastUnit: String, Codable, Sendable {
    case celsius
    case fahrenheit
  }

  @Schemable
  struct ForecastQuery: Codable, Sendable, Equatable {
    /// The city to look up
    @StringOptions(.minLength(2), .pattern("^[A-Z]"))
    let city: String
    @NumberOptions(.minimum(1), .maximum(7))
    let days: Int
    let unit: ForecastUnit?
  }

  @Schemable
  struct ForecastTreeNode: Codable, Sendable {
    let name: String
    let children: [ForecastTreeNode]
  }

  @Schemable
  struct ForecastBounds: Codable, Sendable {
    @NumberOptions(.exclusiveMinimum(0), .exclusiveMaximum(10))
    let score: Double
    @StringOptions(.maxLength(5), .format("email"))
    let code: String
  }

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  extension ForecastQuery: Generable {}

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  extension ForecastBounds: Generable {}

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  extension ForecastTreeNode: Generable {}

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  private func encodedSchema(_ schema: GenerationSchema) throws -> MCP.Value {
    try JSONDecoder().decode(MCP.Value.self, from: JSONEncoder().encode(schema))
  }

  @Suite("Foundation Models bridge")
  struct FoundationModelsBridgeTests {
    @Test("GenerationSchema keeps declared property order and enforceable constraints")
    func generationSchemaKeepsEnforceableConstraints() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let schema = try encodedSchema(
        GenerationSchema(schema: ForecastQuery.schema, name: "ForecastQuery")
      )
      let properties = try #require(schema.objectValue?["properties"]?.objectValue)

      #expect(schema.objectValue?["x-order"] == ["city", "days", "unit"])
      #expect(schema.objectValue?["required"] == ["city", "days"])
      #expect(properties["city"]?.objectValue?["description"] == "The city to look up")
      #expect(properties["days"]?.objectValue?["minimum"] == 1)
      #expect(properties["days"]?.objectValue?["maximum"] == 7)
      #expect(properties["unit"]?.objectValue?["enum"] == ["celsius", "fahrenheit"])
    }

    @Test("Constraints that generation cannot express are dropped but still validated")
    func unenforcedConstraintsAreStillValidated() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let schema = try encodedSchema(ForecastQuery.generationSchema)
      let city = try #require(
        schema.objectValue?["properties"]?.objectValue?["city"]?.objectValue
      )
      #expect(city["minLength"] == nil)
      #expect(city["pattern"] == nil)

      let content = try GeneratedContent(json: #"{"city":"zurich","days":2}"#)
      #expect(throws: ParseAndValidateIssue.self) {
        _ = try ForecastQuery(content)
      }
    }

    @Test(
      "Exclusive bounds are loosened to inclusive and the boundary value is rejected afterwards"
    )
    func exclusiveBoundsAreLoosened() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let schema = try encodedSchema(ForecastBounds.generationSchema)
      let properties = try #require(schema.objectValue?["properties"]?.objectValue)
      let score = try #require(properties["score"]?.objectValue)
      #expect(score["minimum"] == 0)
      #expect(score["maximum"] == 10)
      #expect(score["exclusiveMinimum"] == nil)
      #expect(score["exclusiveMaximum"] == nil)

      let code = try #require(properties["code"]?.objectValue)
      #expect(code["maxLength"] == nil)
      #expect(code["format"] == nil)

      let boundary = try GeneratedContent(json: #"{"score":10,"code":"a@b.c"}"#)
      #expect(throws: ParseAndValidateIssue.self) {
        _ = try ForecastBounds(boundary)
      }

      let tooLong = try GeneratedContent(json: #"{"score":5,"code":"abc@example.com"}"#)
      #expect(throws: ParseAndValidateIssue.self) {
        _ = try ForecastBounds(tooLong)
      }

      let valid = try GeneratedContent(json: #"{"score":5,"code":"a@b.c"}"#)
      #expect(try ForecastBounds(valid).score == 5)
    }

    @Test("Recursive types are unconstrained during generation but validated afterwards")
    func recursiveTypesAreValidatedAfterGeneration() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let schema = try encodedSchema(ForecastTreeNode.generationSchema)
      let children = try #require(
        schema.objectValue?["properties"]?.objectValue?["children"]?.objectValue
      )
      let items = try #require(children["items"]?.objectValue)
      #expect(items["$ref"] == "#/$defs/GeneratedContent")

      let valid = try GeneratedContent(
        json: #"{"name":"root","children":[{"name":"leaf","children":[]}]}"#
      )
      #expect(try ForecastTreeNode(valid).children.first?.name == "leaf")

      let invalid = try GeneratedContent(
        json: #"{"name":"root","children":[{"children":[]}]}"#
      )
      #expect(throws: ParseAndValidateIssue.self) {
        _ = try ForecastTreeNode(invalid)
      }
    }

    @Test("Schemable & Codable types round-trip through Generable")
    func generableRoundTrip() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let content = try GeneratedContent(
        json: #"{"city":"Zurich","days":3,"unit":"celsius"}"#
      )
      let query = try ForecastQuery(content)
      #expect(query == ForecastQuery(city: "Zurich", days: 3, unit: .celsius))

      let regenerated = try ForecastQuery(query.generatedContent)
      #expect(regenerated == query)
    }

    @Test("Generable rejects out-of-range values")
    func generableRejectsInvalidContent() throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let content = try GeneratedContent(json: #"{"city":"Zurich","days":12}"#)
      #expect(throws: ParseAndValidateIssue.self) {
        _ = try ForecastQuery(content)
      }
    }

    @Test("Non-object roots cannot become generation schemas")
    func nonObjectRootThrows() {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      #expect(throws: GenerationSchema.JSONSchemaError.self) {
        _ = try GenerationSchema(schema: JSONString(), name: "Text")
      }
    }

    @Test("MCPTool wraps as a LanguageModelSession tool")
    func languageModelToolRunsTheToolkitPipeline() async throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let tool = try MultiplicationTool().languageModelTool()
      #expect(tool.name == "multiplication")
      #expect(tool.description == "Multiply two integers and return the product.")

      let product = try await tool.call(
        arguments: GeneratedContent(json: #"{"multiplicand":6,"multiplier":7}"#)
      )
      #expect(product == "42")

      let invalid = try await tool.call(
        arguments: GeneratedContent(json: #"{"multiplicand":6}"#)
      )
      #expect(invalid.hasPrefix("Error: Arguments for tool multiplication failed"))
    }

    @Test("Tool errors and structured output are formatted as text")
    func languageModelToolFormatsResults() async throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let failing = try ToolErrorTool().languageModelTool()
      let error = try await failing.call(
        arguments: GeneratedContent(json: #"{"shouldError":true}"#)
      )
      #expect(error == "Error: Something went wrong\n\nPlease check your input")

      let structured = try StructuredToolType().languageModelTool()
      let output = try await structured.call(arguments: GeneratedContent(json: #"{"value":5}"#))
      #expect(output == #"{"doubled":10}"#)
    }

    @Test("Arguments must be an object")
    func languageModelToolRejectsNonObjectArguments() async throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let tool = try MultiplicationTool().languageModelTool()
      await #expect(throws: MCPError.self) {
        _ = try await tool.call(arguments: GeneratedContent(json: "[1, 2]"))
      }
    }

    @Test("Custom messaging formats failures for the model")
    func languageModelToolUsesCustomMessaging() async throws {
      guard #available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *) else { return }

      let messaging = ResponseMessagingFactory.defaultWithOverrides {
        $0.parsingAndValidationFailed = { context in
          .init(content: [.text("Fix the arguments for \(context.toolName)")], isError: true)
        }
      }
      let tool = try MultiplicationTool().languageModelTool(messaging: messaging)
      let result = try await tool.call(arguments: GeneratedContent(json: #"{"multiplicand":6}"#))
      #expect(result == "Error: Fix the arguments for multiplication")
    }
  }
#endif
