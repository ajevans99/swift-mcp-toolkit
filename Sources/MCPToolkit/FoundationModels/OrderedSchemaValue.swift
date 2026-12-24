import OrderedCollections

extension MCP.Value {
  /// Converts a schema to an MCP value, recording each object's declared property order.
  ///
  /// `MCP.Value` objects are unordered, while swift-json-schema emits `properties` in declaration
  /// order. FoundationModels generates properties in schema order, so the order is carried in the
  /// non-standard `x-order` keyword that the SDK's `GenerationSchema(jsonSchema:name:)` honors.
  /// The keyword is only added at schema positions, never inside data such as `const` or `enum`.
  init(orderedSchemaValue schemaValue: SchemaValue) throws {
    switch schemaValue {
    case .boolean(let bool):
      self = .bool(bool)
    case .object(let dict):
      self = try Self.orderedSchema(.object(dict))
    }
  }

  private static let schemaKeywords: Set<String> = [
    "items", "additionalProperties", "additionalItems", "contains", "not", "if", "then", "else",
    "propertyNames", "unevaluatedItems", "unevaluatedProperties",
  ]
  private static let schemaArrayKeywords: Set<String> = ["allOf", "anyOf", "oneOf", "prefixItems"]
  private static let schemaMapKeywords: Set<String> = [
    "properties", "$defs", "definitions", "patternProperties", "dependentSchemas",
  ]

  private static func orderedSchema(_ schema: JSONValue) throws -> MCP.Value {
    guard case .object(let keywords) = schema else {
      return try MCP.Value(value: schema)
    }
    var result: [String: MCP.Value] = [:]
    for (keyword, value) in keywords {
      if schemaKeywords.contains(keyword) {
        if case .array(let tuple) = value {
          result[keyword] = .array(try tuple.map(orderedSchema))
        } else {
          result[keyword] = try orderedSchema(value)
        }
      } else if schemaArrayKeywords.contains(keyword), case .array(let list) = value {
        result[keyword] = .array(try list.map(orderedSchema))
      } else if schemaMapKeywords.contains(keyword), case .object(let map) = value {
        result[keyword] = .object(
          try Dictionary(uniqueKeysWithValues: map.map { ($0.key, try orderedSchema($0.value)) })
        )
      } else {
        result[keyword] = try MCP.Value(value: value)
      }
    }
    if case .object(let properties)? = keywords["properties"], keywords["x-order"] == nil {
      result["x-order"] = .array(properties.keys.map { .string($0) })
    }
    return .object(result)
  }
}
