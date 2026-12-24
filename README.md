# swift-mcp-toolkit

[![CI](https://github.com/ajevans99/swift-mcp-toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/ajevans99/swift-mcp-toolkit/actions/workflows/ci.yml)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fajevans99%2Fswift-mcp-toolkit%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/ajevans99/swift-mcp-toolkit)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fajevans99%2Fswift-mcp-toolkit%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/ajevans99/swift-mcp-toolkit)

A toolkit built on top of the [official Swift SDK for Model Context Protocol server and clients](https://github.com/modelcontextprotocol/swift-sdk) that makes it easy to define strongly-typed tools.

## Requirements

The toolkit is built on `swift-sdk` 1.0 and `swift-json-schema` 0.15:

- Swift 6.2.3 or later (Xcode 26.2 or later)
- macOS 15, iOS 18, Mac Catalyst 18, tvOS 18, visionOS 2 or watchOS 11 or later
- The [Foundation Models bridge](#foundation-models) is available on macOS, iOS and visionOS 26, and
  watchOS 27, and only on toolchains whose SDK includes `FoundationModels`

Upgrading from an earlier release? See [MIGRATING.md](MIGRATING.md).

## What the Toolkit Adds

`swift-sdk` 1.0 provides a high-level tool registry (`Server.addTool`). It handles `tools/list`,
`tools/call`, list-changed notifications, task execution and cancellation. The toolkit plugs into
that registry instead of replacing it, and adds:

- **Typed arguments.** Tool parameters are described once with `@Schemable` or `JSONSchemaBuilder`.
  The same schema is published as the tool's `inputSchema` and used to parse and validate every call.
- **Result and error policy.** Invalid arguments, thrown errors and invalid structured output become
  `isError` results through a customizable `ResponseMessaging`.
- **Resources and structured output** with result builders.
- **Foundation Models** support: use the same tools with an on-device `LanguageModelSession`.

Because tools are registered through the SDK, they coexist with tools you add with the SDK's own
`addTool`, and they are removable with the returned `ToolRegistration`.

## JSON Number Conversion

`swift-json-schema` 0.15 uses lossless JSON numbers that can
represent values beyond MCP's `Int` and `Double` cases, so conversion is checked:

- Mathematical integers that fit `Int` use `.int`, including decimal or exponent spellings
  such as `1.0` and `1e2`. Negative zero is preserved as `.double(-0.0)`.
- Other numbers use `.double` only when the finite double's decimal representation,
  reconstructed with `JSONNumberLiteral`, equals the original mathematical value.
  Ordinary values such as `0.1` remain supported; this is a decimal round-trip policy,
  not a claim that every decimal is exactly representable in binary floating point.
- Numbers that would lose decimal precision, overflow, or underflow to zero throw
  `JSONNumberLiteral.ConversionError`; no values are clamped, replaced with null, or stringified.
  Incoming MCP doubles that are NaN or infinite are rejected without trapping.

`tool.toTool()` and `server.addTool(_:)` throw for unrepresentable input/output schemas or tool
metadata, so the problem surfaces when you register the tool rather than when a client lists tools.
Result metadata conversion errors propagate from tool calls and resource reads through the
existing server error handling. Invalid argument numbers use `ResponseMessaging.unexpectedError`;
invalid structured output numbers use `structuredOutputInvalid` with a decoding issue.

## Quick Start

### Step 1: Define a Tool

Conform to `MCPTool`, describe your parameters using the JSONSchemaBuilder or @Schemable from [`swift-json-schema`](https://github.com/ajevans99/swift-json-schema), and implement the `call(with:)` method.

```swift
struct WeatherTool: MCPTool {
  let name = "weather"
  let description: String? = "Return the weather for a location"

  @Schemable
  enum Unit {
    case fahrenheit
    case celsius
  }

  @Schemable
  @ObjectOptions(.additionalProperties { false })
  struct Parameters {
    /// Location as city, like "Detroit" or "New York"
    let location: String

    /// Unit for temperature
    let unit: Unit
  }

  func call(with arguments: Parameters) async throws(ToolError) -> Content {
    switch arguments.unit {
    case .fahrenheit:
      "The weather in \(arguments.location) is 75°F and sunny."
    case .celsius:
      "The weather in \(arguments.location) is 24°C and sunny."
    }
  }
}
```

<details>
<summary>Compare to see the vanilla <code>swift-sdk</code> approach</summary>

```swift
// Example/Sources/MCPToolkitExample/Tools/VanillaWeatherTool.swift
import MCP

struct VanillaWeatherTool {
  static let name = "weather"

  static func configure(server: Server) async {
    let tool = Tool(
      name: Self.name,
      description: "Return the weather for a location",
      inputSchema: .object([
        "type": .string("object"),
        "additionalProperties": .bool(false),
        "properties": .object([
          "location": .object([
            "type": .string("string"),
            "description": .string("Location as city, like \"Detroit\" or \"New York\""),
          ]),
          "unit": .object([
            "type": .string("string"),
            "enum": .array(["fahrenheit", "celsius"].map { .string($0) }),
            "description": .string("Unit for temperature"),
          ]),
        ]),
        "required": .array([.string("location"), .string("unit")]),
      ])
    )

    await server.addTool(tool) { arguments, _ in
      guard
        case .string(let location)? = arguments["location"],
        case .string(let unit)? = arguments["unit"]
      else {
        return .error("Arguments for tool \(Self.name) failed validation.")
      }

      switch unit {
      case "fahrenheit":
        return .text("The weather in \(location) is 75°F and sunny.")
      case "celsius":
        return .text("The weather in \(location) is 24°C and sunny.")
      default:
        return .error("Arguments for tool \(Self.name) failed validation.")
      }
    }
  }
}
```

The SDK's registry removes the `tools/list` and `tools/call` plumbing, but the schema and the argument
checking are still written and kept in sync by hand.

</details>

### Step 2: Register the Tool with a MCP Server

Create the same `Server` instance you would when using the `swift-sdk`, then call `addTool` with your tool instance.
The optional `messaging:` parameter lets you customise every toolkit-managed response if you want to adjust tone, add metadata, or localise error messages.

```swift
import MCPToolkit

let server = Server(name: "Weather Station", version: "1.0.0")

try await server.addTool(
  WeatherTool(),
  messaging: ResponseMessagingFactory.defaultWithOverrides { overrides in
    overrides.toolThrew = { context in
      CallTool.Result(
        content: [
          .text("Weather machine failure: \(context.error.localizedDescription)")
        ],
        isError: true
      )
    }
  }
)

try await server.start(transport: StdioTransport())
try await server.waitUntilFinished()
```

If you are happy with the toolkit's defaults, simply omit the `messaging:` argument.

`addTool` throws if the tool's schemas cannot be converted (see [JSON Number Conversion](#json-number-conversion)),
and returns a `ToolRegistration` you can use to remove the tool later. The server advertises the `tools`
capability and sends `tools/list_changed` notifications for you.

A few behaviors worth knowing:

- Tools registered with the SDK's own `addTool` and tools registered with the toolkit live in the
  same registry. Do not install your own `tools/list` or `tools/call` handler on the same server.
- The SDK answers unknown tool names itself, so `ResponseMessaging.unknownTool` is not used for
  registered tools.
- The SDK delivers a missing `arguments` object and `{}` identically. If an empty argument payload
  fails the tool's schema, the toolkit responds with `ResponseMessaging.missingArguments`.

### Error Handling

The toolkit provides automatic error handling for tools. Any error thrown from `call(with:)` will be automatically converted to an error response with `isError: true`.

For custom error messages with structured content, throw a `ToolError`:

```swift
struct ValidatedTool: MCPTool {
  let name = "validated"

  @Schemable
  struct Parameters {
    let value: Int
  }

  func call(with arguments: Parameters) async throws(ToolError) -> Content {
    guard arguments.value > 0 else {
      throw ToolError {
        "Invalid input: value must be positive"
        "Received: \(arguments.value)"
        "Please provide a value greater than 0"
      }
    }

    return ["Success! Value is \(arguments.value)"]
  }
}
```

The `ToolError` supports the same `@ToolContentBuilder` syntax as the `Content` return type, allowing you to provide rich, multi-line error messages.

For simple single-line errors, use the convenience initializer:

```swift
throw ToolError("Value must be positive")
```

<details>
<summary><strong>Structured Output Tools</strong></summary>

For tools that need to return both structured data and human-readable content, use `MCPToolWithStructuredOutput`. This is useful when clients need machine-readable data alongside text descriptions.

```swift
import MCPToolkit

struct WeatherTool: MCPToolWithStructuredOutput {
  let name = "get_weather"
  let description = "Get current weather conditions"

  @Schemable
  struct Parameters {
    let location: String
    let units: String? = "celsius"
  }

  @Schemable
  struct Output {
    let temperature: Double
    let conditions: String
    let humidity: Int
    let windSpeed: Double
  }

  func produceOutput(with arguments: Parameters) async throws(ToolError) -> Output {
    // Fetch weather data from an API
    let data = try await weatherAPI.fetch(
      location: arguments.location,
      units: arguments.units ?? "celsius"
    )

    return Output(
      temperature: data.temp,
      conditions: data.description,
      humidity: data.humidity,
      windSpeed: data.windSpeed
    )
  }

  func content(for output: Output, arguments: Parameters) throws(ToolError) -> Content {
    "🌡️ Temperature: \(output.temperature)°"
    "☁️ Conditions: \(output.conditions)"
    "💧 Humidity: \(output.humidity)%"
    "💨 Wind Speed: \(output.windSpeed) m/s"
  }
}
```

The `content(for:)` method is optional. If you only need structured output without text content, you can omit it:

```swift
struct DataTool: MCPToolWithStructuredOutput {
  let name = "get_data"

  @Schemable
  struct Parameters {
    let query: String
  }

  @Schemable
  struct Output {
    let results: [Result]
    let count: Int
  }

  func produceOutput(with arguments: Parameters) async throws(ToolError) -> Output {
    let results = try await database.query(arguments.query)
    return Output(results: results, count: results.count)
  }

  // No content(for:arguments:) needed - purely structured output
}
```

The structured output is automatically validated against your `Output` schema and included in the tool response.

</details>

### Progress, Tasks and Request Context

Tools registered with `addTool` run inside the SDK's task machinery. Declare `execution` to let
capable clients run a slow tool as a task. Arguments are validated before any task is created, so invalid
arguments get an inline `isError` result rather than a task that fails. Use `ToolCallContext.current` to report progress or reach
the SDK's `HandlerContext` for the request:

```swift
struct IndexTool: MCPTool {
  let name = "reindex"
  var execution: Tool.Execution? { .taskOptional }

  @Schemable
  struct Parameters {
    let collection: String
  }

  func call(with arguments: Parameters) async throws(ToolError) -> Content {
    try? await ToolCallContext.current?.reportProgress(0.5, total: 1, message: "Halfway")
    return "Reindexed \(arguments.collection)"
  }
}

await server.serveTasks(with: TaskManager())  // once, before starting the server
try await server.addTool(IndexTool())
```

`ToolCallContext.current` is `nil` when the tool is called outside a server request, for example from
a unit test or as a [Foundation Models tool](#foundation-models). Errors thrown from `call(with:)` become
`isError` results rather than failing the task; cancellation and `MCPError`s propagate to the SDK.

## Foundation Models

On macOS, iOS and visionOS 26 and watchOS 27 (not tvOS), the same tools can be used with an on-device
`LanguageModelSession`. These APIs only exist when `FoundationModels` can be imported, and you need
`#available` checks if your deployment target is older.

> [!NOTE]
> `MCPToolkit` re-exports `MCP`, so `Tool` is ambiguous in files that also `import FoundationModels`.
> Write `MCP.Tool` or `FoundationModels.Tool` there.

### Use an `MCPTool` in a session

```swift
import FoundationModels
import MCPToolkit

let session = LanguageModelSession(
  tools: [try WeatherTool().languageModelTool()],
  instructions: "Answer weather questions with the weather tool."
)
let response = try await session.respond(to: "What's the weather in Detroit in celsius?")
```

`languageModelTool()` wraps the tool in an `MCPLanguageModelTool`, a `FoundationModels.Tool`. It
publishes the tool's schema for guided generation, then runs the same parse-and-validate pipeline as
`addTool` before calling `call(with:)`. Validation failures and errors are returned to the model as text
(through `ResponseMessaging`) so it can correct the call.

### Make a `@Schemable` type `Generable`

```swift
@Schemable
struct Forecast: Codable, Sendable {
  @NumberOptions(.minimum(1), .maximum(7))
  let days: Int
  let city: String
}

extension Forecast: Generable {}

let forecast = try await session.respond(to: "Plan a week in Zurich", generating: Forecast.self)
```

An empty extension is enough for a `Schemable & Codable` type: the toolkit supplies `generationSchema`,
`init(_: GeneratedContent)` and `generatedContent`. You can also create a schema directly with
`GenerationSchema(schema: Forecast.schema, name: "Forecast")`.

### What is enforced during generation, and what is only validated

A `GenerationSchema` can express only part of JSON Schema, and the conversion loosens what it cannot
express rather than rejecting it. The model is *guided* by the schema, while the toolkit's JSON Schema
validation is the source of truth. Constraints in the second row below can still be violated by the
generated content; they are caught when the content is parsed, which fails with
`ParseAndValidateIssue` for `Generable` types and becomes an error result for
`MCPLanguageModelTool`.

| During generation | Keywords |
|---|---|
| Enforced | `type`, `properties`, `required`, `additionalProperties: false`, `description`, `items`, string `enum`, `minimum`/`maximum`, `minItems`/`maxItems`, `anyOf` and local `$ref` |
| Loosened | `exclusiveMinimum`/`exclusiveMaximum` become inclusive bounds |
| Not enforced | `pattern`, `format`, `minLength`, `maxLength`, `multipleOf`, and the recursive part of `$dynamicRef` (for example a `@Schemable` tree whose children are the same type) |

Other keywords are not guaranteed to guide generation, and a schema whose root is not an object
cannot be converted at all (`GenerationSchema.JSONSchemaError`). `Generable.generationSchema` cannot throw,
so it traps for a type that cannot be converted; call `GenerationSchema(schema:name:)` yourself if you
want to handle that error.

## Running the Example Server with MCP Inspector

[MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector) is an interactive development tool for MCP servers.

To install MCP Inspector, run:

```bash
npm install -g @modelcontextprotocol/inspector
```

Then you can run the [example cli](./Example) with either stdio or HTTP transport modes.

### Stdio

To run the example server with stdio transport, use:

```bash
npx @modelcontextprotocol/inspector@latest swift run MCPToolkitExample --transport stdio
```

This will start the server and connect it to MCP Inspector.

![MCP Inspector screenshot (STDIO mode)](./docs/images/mcp-inspector-stdio.png)

### HTTP

In HTTP mode, the CLI will spin up a [Vapor web server](https://vapor.codes) (on port 8080 by default) with MCP tools at `/mcp` endpoint.
The Vapor handlers forward requests to the SDK's `StatelessHTTPServerTransport` and `StatefulHTTPServerTransport`
(see [`MCPHTTPRouter`](Example/Sources/MCPToolkitExample/Vapor/MCPHTTPRouter.swift)), so both session-based and stateless clients are served.

First start the Vapor server:

```bash
swift run MCPToolkitExample --transport http
```

Then in another terminal, start MCP Inspector and connect to the server:

```bash
npx @modelcontextprotocol/inspector@latest --server-url http://127.0.0.1:8080/mcp --transport http
```

![MCP Inspector screenshot (HTTP mode)](./docs/images/mcp-inspector-http.png)

## Resources

MCP Resources allow servers to expose data that clients can read. This is useful for providing context like documentation, configuration files, or dynamic content.

### Defining a Resource

Conform to `MCPResource` and use the `@ResourceContentBuilder` to define your content declaratively:

```swift
import MCPToolkit

struct DocumentationResource: MCPResource {
  let uri = "docs://api/overview"
  let name: String? = "API Overview"
  let description: String? = "Complete API documentation"
  let mimeType: String? = "text/markdown"

  var content: Content {
    """
    # API Documentation

    Welcome to our API!
    """
  }
}
```

### Multiple Content Blocks

Use `Group` to combine multiple strings with optional custom separators and MIME types:

```swift
struct HTMLPageResource: MCPResource {
  let uri = "ui://widget/page.html"
  let name: String? = "Widget Page"

  var content: Content {
    // HTML content with default newline separator
    Group {
      "<!DOCTYPE html>"
      "<html>"
      "<head><title>My Widget</title></head>"
      "<body><h1>Hello!</h1></body>"
      "</html>"
    }
    .mimeType("text/html")

    // CSS with custom separator
    Group(separator: " ") {
      ".widget { color: blue; }"
      ".title { font-size: 20px; }"
    }
    .mimeType("text/css")
  }
}
```

### Binary Blobs

Resources can provide binary content (images, PDFs, etc.) as base64-encoded strings:

```swift
struct ImageResource: MCPResource {
  let uri = "data://images/logo.png"
  let name: String? = "Company Logo"

  var content: Content {
    // Provide base64-encoded binary data
    let base64PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB..."
    ResourceContentItem.blob(base64PNG, mimeType: "image/png")
  }
}

// Mix text and binary content
struct DocumentWithImagesResource: MCPResource {
  let uri = "doc://report"

  var content: Content {
    Group {
      "# Monthly Report"
      "See the chart below."
    }
    .mimeType("text/markdown")

    // Embed a chart image
    ResourceContentItem.blob(chartImageBase64, mimeType: "image/png")

    Group {
      "## Summary"
      "Data shows positive trends."
    }
    .mimeType("text/markdown")
  }
}
```

### Registering Resources

Register resources with your MCP server just like tools. `addResource` uses the SDK's resource registry, so the server advertises the `resources` capability for you and resources can be removed through the returned `ResourceRegistration`:

```swift
let server = Server(name: "Documentation Server", version: "1.0.0")

await server.addResource(DocumentationResource())
await server.addResource(HTMLPageResource())
await server.addResource(ImageResource())
```

## Documentation

Full API documentation is available on Swift Package Index [here](https://swiftpackageindex.com/ajevans99/swift-mcp-toolkit/main/documentation/mcptoolkit).

## Installation

### Swift Package Manager

Add `swift-mcp-toolkit` to your `Package.swift`:

```swift
dependencies: [
  .package(url: "https://github.com/ajevans99/swift-mcp-toolkit.git", from: "0.4.0")
]
```

Then add the dependency to your target:

```swift
.target(
  name: "YourTarget",
  dependencies: [
    .product(name: "MCPToolkit", package: "swift-mcp-toolkit")
  ]
)
```

## Contributing

We welcome contributions! Please see [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.

## Resources

- [MCP Official Documentation](https://modelcontextprotocol.io/docs)
- [Example MCP Servers](https://github.com/modelcontextprotocol/servers)
- [Swift SDK - MCP](https://github.com/modelcontextprotocol/swift-sdk)
- [Swift JSON Schema](https://github.com/ajevans99/swift-json-schema)
