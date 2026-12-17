import MCP

/// A hand-rolled weather tool that relies only on the `swift-sdk` primitives.
///
/// This demonstrates the amount of boilerplate required when you are not using `MCPToolkit`:
/// the JSON Schema is written by hand, and arguments are validated and converted manually.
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
