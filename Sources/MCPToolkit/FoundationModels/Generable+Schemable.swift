#if canImport(FoundationModels)
  import Foundation
  import FoundationModels

  /// Default `Generable` witnesses for types that already describe themselves with `@Schemable`.
  ///
  /// Conform with an empty extension:
  ///
  /// ```swift
  /// @Schemable
  /// struct Forecast: Codable, Sendable {
  ///   @StringOptions(.enumeration(["celsius", "fahrenheit"]))
  ///   let unit: String
  ///   @NumberOptions(.minimum(1), .maximum(7))
  ///   let days: Int
  /// }
  ///
  /// extension Forecast: Generable {}
  /// ```
  ///
  /// - ``Generable/generationSchema`` is derived from the type's JSON Schema; see
  ///   ``FoundationModels/GenerationSchema/init(schema:name:)`` for which constraints guide the
  ///   model. The schema is built when first requested and traps if it cannot be converted, because
  ///   the protocol requirement cannot throw. Types with a non-object root are not supported.
  /// - ``Generable/init(_:)`` parses and validates the generated content against the full JSON
  ///   Schema and throws ``ParseAndValidateIssue`` if it does not conform, so constraints the model
  ///   was not held to during generation (for example `pattern` or `minLength`) are still checked.
  /// - ``Generable/generatedContent`` encodes the value with `JSONEncoder`.
  @available(macOS 26.0, iOS 26.0, visionOS 26.0, watchOS 27.0, *)
  @available(tvOS, unavailable)
  extension Generable where Self: Schemable & Encodable, Self.Schema.Output == Self {
    public static var generationSchema: GenerationSchema {
      do {
        return try GenerationSchema(schema: Self.schema, name: String(describing: Self.self))
      } catch {
        preconditionFailure(
          "\(Self.self) cannot be converted to a GenerationSchema: \(error)"
        )
      }
    }

    public init(_ content: GeneratedContent) throws {
      self = try Self.schema.parseAndValidate(instance: content.jsonString)
    }

    public var generatedContent: GeneratedContent {
      do {
        let data = try JSONEncoder().encode(self)
        return try GeneratedContent(json: String(decoding: data, as: UTF8.self))
      } catch {
        preconditionFailure("\(Self.self) cannot be encoded as GeneratedContent: \(error)")
      }
    }
  }
#endif
