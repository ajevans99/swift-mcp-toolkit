// swift-tools-version: 6.2.3
import PackageDescription

let package = Package(
  name: "swift-mcp-toolkit",
  defaultLocalization: "en",
  platforms: [
    .iOS(.v18),
    .macOS(.v15),
    .macCatalyst(.v18),
    .tvOS(.v18),
    .visionOS(.v2),
    .watchOS(.v11),
  ],
  products: [
    .library(
      name: "MCPToolkit",
      targets: ["MCPToolkit"]
    )
  ],
  dependencies: [
    .package(url: "https://github.com/ajevans99/swift-json-schema.git", from: "0.15.0"),
    .package(url: "https://github.com/apple/swift-collections.git", from: "1.1.0"),
    .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
    .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0"),
  ],
  targets: [
    .target(
      name: "MCPToolkit",
      dependencies: [
        .product(name: "JSONSchema", package: "swift-json-schema"),
        .product(name: "JSONSchemaBuilder", package: "swift-json-schema"),
        .product(name: "Logging", package: "swift-log"),
        .product(name: "OrderedCollections", package: "swift-collections"),
        .product(name: "MCP", package: "swift-sdk"),
      ]
    ),
    .testTarget(
      name: "MCPToolkitTests",
      dependencies: ["MCPToolkit"]
    ),
  ]
)
