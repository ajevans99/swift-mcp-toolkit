extension Server {
  /// Registers a toolkit resource in the MCP Swift SDK's resource registry.
  ///
  /// The resource is published through the SDK's `resources/list` handler and its content is served
  /// through `resources/read`, so it coexists with resources added through the SDK's own
  /// `addResource` and `addResourceTemplate`. Reading a URI that is not registered fails with the
  /// SDK's `resourceNotFound` error.
  ///
  /// ## Example
  ///
  /// ```swift
  /// let server = Server(name: "Resource Server", version: "1.0.0")
  ///
  /// await server.addResource(WidgetResource())
  /// await server.addResource(DocumentResource())
  /// ```
  ///
  /// - Parameter resource: The resource that should be surfaced to MCP clients.
  /// - Returns: A registration that removes the resource when `remove()` is called.
  /// - SeeAlso: https://modelcontextprotocol.io/specification/2025-11-25/server/resources
  @discardableResult
  public func addResource(_ resource: some MCPResource) -> ResourceRegistration {
    addResource(resource.toResource()) { _ in
      try await resource.read(uri: resource.uri)
    }
  }

  /// Registers the provided resources with the MCP server.
  ///
  /// - Parameter resources: The collection of resources that should be surfaced to MCP clients.
  @available(
    *,
    deprecated,
    message:
      "Use 'addResource(_:)' for each resource. register(resources:) now delegates to the SDK's resource registry."
  )
  public func register(resources: [any MCPResource]) async {
    for resource in resources {
      addResource(resource)
    }
  }
}
