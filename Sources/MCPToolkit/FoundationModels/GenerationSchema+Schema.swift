#if canImport(FoundationModels)
  import FoundationModels

  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  @available(tvOS, unavailable)
  extension GenerationSchema {
    /// Creates a generation schema from a swift-json-schema component.
    ///
    /// The component's JSON Schema is converted with the MCP Swift SDK's
    /// `GenerationSchema(jsonSchema:name:)`, and property declaration order is preserved so the
    /// model generates properties in the order your Swift type declares them. The root must be an
    /// object schema, which is what `@Schemable` structs and ``MCPTool/parameters`` produce.
    ///
    /// ## What the model is constrained by
    ///
    /// A generation schema can only express a subset of JSON Schema, and the conversion loosens
    /// constraints it cannot represent instead of narrowing them. Treat it as guidance for the model
    /// and keep runtime validation (``MCPTool`` does this for you) as the source of truth.
    ///
    /// | Keyword | During generation |
    /// |---|---|
    /// | `type`, `properties`, `required`, `additionalProperties: false`, `description`, `items` | Enforced |
    /// | String `enum` | Enforced |
    /// | `minimum`, `maximum` | Enforced |
    /// | `minItems`, `maxItems` | Enforced |
    /// | `anyOf` (for example enums with associated values) and local `$ref` | Enforced as choices |
    /// | `exclusiveMinimum`, `exclusiveMaximum` | **Loosened** to inclusive `minimum`/`maximum` |
    /// | `pattern`, `format`, `minLength`, `maxLength`, `multipleOf` | **Not enforced** |
    /// | `$dynamicRef` (recursive `@Schemable` types) | **Not enforced**: the recursive part is unconstrained |
    ///
    /// Other keywords are not guaranteed to be enforced either; the conversion may drop them or
    /// throw `GenerationSchema.JSONSchemaError`.
    ///
    /// Values that violate an unenforced or loosened keyword can still be generated. They are
    /// rejected when the generated content is parsed and validated against the full schema, for
    /// example by ``MCPLanguageModelTool`` or the `Generable` conformance for `Schemable` types.
    ///
    /// - Parameters:
    ///   - schema: The schema component to convert, such as `Forecast.schema`.
    ///   - name: The name of the generation schema, typically the type or tool name.
    /// - Throws: A number conversion error if the schema contains a number MCP cannot represent
    ///   exactly, or `GenerationSchema.JSONSchemaError` if FoundationModels cannot represent the
    ///   schema, for example when the root is not an object.
    public init<Component: JSONSchemaComponent>(schema: Component, name: String) throws {
      try self.init(
        jsonSchema: MCP.Value(orderedSchemaValue: schema.schemaValue),
        name: name
      )
    }
  }
#endif
