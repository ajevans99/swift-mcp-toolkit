import Testing

@testable import MCPToolkit

@Suite("Ordered schema conversion")
struct OrderedSchemaConversionTests {
  @Test("Property order is recorded at every schema position but never inside data")
  func recordsOrderAtSchemaPositions() throws {
    let schema = try JSONValue.parse(
      """
      {
        "type": "object",
        "properties": {
          "zebra": {"type": "string"},
          "properties": {
            "type": "object",
            "properties": {"b": {"type": "string"}, "a": {"type": "string"}}
          },
          "list": {"type": "array", "items": {"type": "object", "properties": {"y": {}, "x": {}}}}
        },
        "const": {"properties": {"q": 1, "p": 2}}
      }
      """
    )
    guard case .object(let keywords) = schema else {
      Issue.record("Expected an object schema")
      return
    }

    let value = try MCP.Value(orderedSchemaValue: .object(keywords))
    let root = try #require(value.objectValue)
    #expect(root["x-order"] == ["zebra", "properties", "list"])

    let nested = try #require(root["properties"]?.objectValue?["properties"]?.objectValue)
    #expect(nested["x-order"] == ["b", "a"])

    let items = try #require(
      root["properties"]?.objectValue?["list"]?.objectValue?["items"]?.objectValue
    )
    #expect(items["x-order"] == ["y", "x"])

    let const = try #require(root["const"]?.objectValue)
    #expect(const["x-order"] == nil)
  }
}
