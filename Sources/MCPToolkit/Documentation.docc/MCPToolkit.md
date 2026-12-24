# `MCPToolkit`

Build Model Context Protocol (MCP) tools in Swift using structured concurrency, JSON Schema builders, and the official [`swift-sdk`](https://github.com/modelcontextprotocol/swift-sdk).

## Overview

The MCP specification standardises how AI assistants discover and invoke server-side tools. This package focuses on the tooling surface that server authors most frequently implement:

- `MCPTool` defines a strongly typed contract between your Swift code and `tools/call` requests.
- `Server/addTool(_:messaging:)` registers a tool in the SDK 1.0 tool registry, so clients can list and execute it, while exposing hooks for customising toolkit-managed responses.
- `MCPTool/call(arguments:)` bridges raw MCP arguments into validated Swift values using `JSONSchemaBuilder`.
- `MCPTool/languageModelTool(messaging:)` exposes the same tool to an on-device Foundation Models `LanguageModelSession` on supported OS versions.

### Why MCPToolkit?

- **Spec-aligned defaults** – input schemas and validation mirror the
  [MCP tools spec](https://modelcontextprotocol.io/specification/latest/server/tools).
- **Type-safe ergonomics** – swift-json-schema's builders and macros keeps your tool parameters expressive while avoiding manual JSON parsing and validation.
- **Concurrency-first** – tools are `Sendable` and embrace Swift's `async`/`await`.
- **Built on the SDK registry** – toolkit tools coexist with tools added through `swift-sdk`'s own `addTool`.

### How to Adopt

1. **Describe Parameters** using the schema builder:

   ```swift
   struct WeatherTool: MCPTool {
     let name = "weather"

     @Schemable
     struct Parameters {
       let city: String
       let useMetric: Bool
     }

     func call(with arguments: Parameters) async throws(ToolError) -> Content {
       guard !arguments.city.isEmpty else {
         throw ToolError("City name cannot be empty")
       }
       
       let summary = try await fetchWeather(for: arguments.city, metric: arguments.useMetric)
       return [summary]
     }
   }
   ```

2. **Register Tools** on your `Server` and optionally tailor messaging:

   ```swift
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
   ```

   `addTool` throws if the tool's schemas contain numbers MCP cannot represent exactly, and returns a
   `ToolRegistration` that removes the tool when you call it.

3. **Respond to Clients** – incoming `tools/call` requests are parsed, validated, and routed without additional glue code.

### Progress and Tasks

Set `MCPTool/execution` to let capable clients run a tool as a task. Inside the tool,
`ToolCallContext/current` exposes the SDK's task context for progress reporting and the request's `HandlerContext`.
It is `nil` when a tool runs outside a server request.

### Foundation Models

On macOS, iOS and visionOS 26 and watchOS 27, `MCPTool/languageModelTool(messaging:)` wraps a tool as a
`FoundationModels.Tool`, and `@Schemable` types can adopt `Generable` with an empty extension.
The conversion to a `GenerationSchema` guides the model with the part of the JSON Schema that generation can
express (types, required properties, ranges, array sizes, enums and choices). Keywords such as `pattern`, `format`,
`minLength`, `maxLength` and `multipleOf` are not enforced while the model generates, exclusive bounds become inclusive, and
the recursive part of a `$dynamicRef` is unconstrained. These constraints are still enforced when the generated
arguments are validated, and violations surface as an error result or a `ParseAndValidateIssue`. See
`FoundationModels/GenerationSchema/init(schema:name:)` for the full table.

### Error Handling

Tools can throw errors that are automatically converted to error responses. For custom error content, throw a `ToolError`:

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
      }
    }
    
    return ["Success! Value is \(arguments.value)"]
  }
}
```

### Resources

MCP Resources let servers expose data that clients can read. Define resources using the `MCPResource` protocol and the `@ResourceContentBuilder`:

```swift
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

For multiple content blocks with different MIME types, use `Group`:

```swift
struct HTMLPageResource: MCPResource {
  let uri = "ui://widget/page.html"
  let name: String? = "Widget Page"

  var content: Content {
    Group {
      "<!DOCTYPE html>"
      "<html><body>Hello!</body></html>"
    }
    .mimeType("text/html")

    Group(separator: " ") {
      ".widget { color: blue; }"
    }
    .mimeType("text/css")
  }
}
```

For binary content (images, PDFs, etc.), use `ResourceContentItem.blob()` with base64-encoded data:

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

// Mix text and binary content in a single resource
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
      "## Conclusion"
      "Data shows positive trends."
    }
    .mimeType("text/markdown")
  }
}
```

Register resources on your server:

```swift
let server = Server(name: "Documentation Server", version: "1.0.0")

await server.addResource(DocumentationResource())
await server.addResource(HTMLPageResource())
```

## Topics

### Core APIs

- `MCPTool`
- `MCPTool/call(arguments:)`
- `MCPTool/toTool()`
- `MCPTool/execution`
- `ToolCallContext`
- `ToolError`
- `ToolContentItem`
- `ToolContentBuilder`
- `Server/addTool(_:messaging:)`
- `ResponseMessaging`
- `DefaultResponseMessaging`
- `ResponseMessagingFactory`

### Resources

- `MCPResource`
- `MCPResource/content`
- `ResourceContentItem`
- `Group`
- `Server/addResource(_:)`

### Foundation Models

- `MCPLanguageModelTool`
- `MCPTool/languageModelTool(messaging:)`
- `FoundationModels/GenerationSchema/init(schema:name:)`
