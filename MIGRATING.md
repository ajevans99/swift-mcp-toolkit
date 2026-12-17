# Migrating to the swift-sdk 1.0 toolkit

This is the first release of `swift-mcp-toolkit` built on [`swift-sdk`](https://github.com/modelcontextprotocol/swift-sdk) 1.0
and `swift-json-schema` 0.15. It is a breaking release.

The upstream changes are described in the SDK's [migration guide](https://github.com/modelcontextprotocol/swift-sdk/blob/1.0.0/docs/migration.md).
This page covers what changes in the toolkit's own API and how to adapt.

## Requirements

| | Before | Now |
|---|---|---|
| Swift tools | 6.0 | 6.2.3 (Xcode 26.2) |
| Platforms | macOS 14, iOS 17, tvOS 17, watchOS 10 | macOS 15, iOS 18, Mac Catalyst 18, tvOS 18, visionOS 2, watchOS 11 |
| `swift-sdk` | 0.12 | 1.0.0 |
| `swift-json-schema` | 0.14 | 0.15 |

Update your `Package.swift` platforms and `swift-tools-version`, and depend on a toolkit release built on SDK 1.0.

## Registering tools

`Server.register(tools:messaging:)` still compiles but is deprecated. It now delegates to the SDK's
tool registry and cannot report conversion failures, so it logs and skips any tool whose schemas contain numbers MCP cannot
represent.

```swift
// Before
await server.register(tools: [GreetingTool(), MathTool()])

// After
try await server.addTool(GreetingTool())
try await server.addTool(MathTool())
```

- `addTool` is `throws` (and `async`) because it converts the tool's schemas up front. Failures that used to
  fail `tools/list` now surface at registration.
- It returns a `ToolRegistration`; call `await registration.remove()` to unregister the tool. The result is discardable.
- You no longer need `capabilities: .init(tools: .init(listChanged: true))`. The SDK advertises the `tools` capability and sends
  `tools/list_changed` for you.
- Registered tools coexist with tools added through the SDK's own `Server.addTool`. Remove any custom
  `ListTools`/`CallTool` handlers on the same server (see [Handler registration](#handler-registration)); the registry owns those methods.

### Resources

```swift
// Before
await server.register(resources: [DocumentationResource(), HTMLPageResource()])

// After
await server.addResource(DocumentationResource())
await server.addResource(HTMLPageResource())
```

`register(resources:)` is deprecated and delegates to `addResource`. `addResource` returns a `ResourceRegistration`.

## Behavior changes

- **Unknown tools.** The SDK answers unknown tool names itself, so `ResponseMessaging.unknownTool` is no longer
  reachable for tools you registered. Implementations still compile.
- **Missing arguments.** The SDK passes a missing `arguments` object and `{}` identically. If an empty argument payload does
  not satisfy the tool's schema, the toolkit responds with `ResponseMessaging.missingArguments`; non-empty payloads that
  fail keep producing the parsing and validation messages.
- **Errors.** Errors thrown from `call(with:)` and failed validation still become `isError` results. `MCPError`s and cancellation
  propagate to the SDK, so a cancelled request is cancelled rather than reported as a tool error.
- **Validation happens before tasks.** Arguments are parsed and validated before the SDK can turn the call into a task, so a
  task-capable client that sends invalid arguments to a task-eligible tool receives the `isError` result inline instead of a task
  that then fails.
- **Annotations.** `Tool.Annotations` is now an array-literal set of hints. `MCPTool.annotations` defaults to `[]` instead of `nil`.
- **`MCPTool.callToolResult(with:)`** keeps its signature. If you override it, your override still runs.

## Content and metadata

- `ToolContentItem(imageData:mimeType:)` and `ToolContentItem(audioData:mimeType:)` take `Data`, not a base64 `String`. The SDK
  encodes the base64 for you. The old `String` overloads remain only as `unavailable` stubs, so existing call sites fail to compile
  with the message "Pass Data; swift-sdk 1.0 carries binary content as Data" instead of silently double-encoding.

  ```swift
  // Before
  ToolContentItem(imageData: png.base64EncodedString(), mimeType: "image/png")

  // After
  ToolContentItem(imageData: png, mimeType: "image/png")
  ```

- `_meta:` labels are now `meta:` throughout the SDK, and `Metadata(additionalFields:)` is `Metadata(fields:)`.
  The toolkit's `MCPTool.meta` and `resultMeta` properties are unchanged.
- Content blocks are created with the shorter SDK forms, for example `.text("Hello")` instead of
  `.text(text: "Hello", annotations: nil, _meta: nil)`.
- Resource content exposes `body` (`.text(String)` or `.blob(Data)`) instead of the old `.text`/`.blob` properties.
  `ResourceContentItem.blob(_:mimeType:)` in a resource's `content` still accepts base64 text.
- The toolkit's conversion from schema values to `MCP.Value` no longer has a `.data` case, because the SDK removed `Value.data`.
  Image and audio payloads are `Data` on content blocks instead.

## Handler registration

If you registered handlers yourself:

| Before | After |
|---|---|
| `server.withMethodHandler(ListTools.self) { … }` | `server.addTool(_:handler:)`, or `server.setHandler(for: ListTools.self) { … }` for a custom list |
| `server.withMethodHandler(CallTool.self) { … }` | `server.addTool(_:handler:)` |
| `server.waitUntilCompleted()` | `try await server.waitUntilFinished()` |

Do not combine a custom `tools/list` or `tools/call` handler with `addTool` on the same server. The `Example`
package's `VanillaWeatherTool` shows the SDK-only version.

## New in this release

- **`ToolCallContext.current`** gives a running tool the SDK's `TaskContext`, for progress reports, elicitation and
  `HandlerContext`. It is `nil` outside a server request. `MCPTool.call(with:)` is unchanged.
- **`MCPTool.execution`** publishes `Tool.Execution` (`.taskOptional`/`.taskRequired`). Call `server.serveTasks(with: TaskManager())` to let
  clients run tools as tasks. The SDK only includes `execution` in `tools/list` for protocol revisions that define it.
- **Foundation Models bridge** (macOS, iOS and visionOS 26, watchOS 27; not tvOS): `MCPTool.languageModelTool()`,
  `GenerationSchema(schema:name:)`, and a default `Generable` implementation for `Schemable & Codable` types.
  Constraints that a `GenerationSchema` cannot express (`pattern`, `format`, `minLength`, `maxLength`, `multipleOf`, recursion through
  `$dynamicRef`) are not enforced while the model generates, and exclusive bounds become inclusive. They are still enforced by
  runtime validation. See the README's [Foundation Models](README.md#foundation-models) section.
- **HTTP example.** The `Example` package now serves HTTP through the SDK's `StatelessHTTPServerTransport` and
  `StatefulHTTPServerTransport` instead of a hand-written Vapor transport.
