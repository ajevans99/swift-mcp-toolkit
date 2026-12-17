import Foundation
import MCP
import NIOCore
import Vapor

/// Routes Vapor requests to the MCP Swift SDK's Streamable HTTP server transports.
///
/// The SDK serves two protocol eras from one endpoint:
///
/// - A request whose `MCP-Protocol-Version` header names a stateless revision goes to one shared
///   server on a `StatelessHTTPServerTransport`.
/// - Every other request belongs to a handshake session: `initialize` creates a server and a
///   `StatefulHTTPServerTransport`, and later requests are routed by their `Mcp-Session-Id` header.
///
/// `makeServer` registers the toolkit's tools, so the same `MCPTool` types serve both eras.
actor MCPHTTPRouter {
  private struct Session {
    let server: MCP.Server
    let transport: StatefulHTTPServerTransport
    var lastUsed = Date()
    /// Requests whose response, or SSE stream, has not ended.
    var inFlight = 0
  }

  static let maxSessions = 100
  static let idleTimeout: TimeInterval = 600

  private let makeServer: @Sendable () async throws -> MCP.Server
  private let stateless = StatelessHTTPServerTransport()
  private var sessions: [String: Session] = [:]
  private var pendingSessions = 0

  init(makeServer: @escaping @Sendable () async throws -> MCP.Server) {
    self.makeServer = makeServer
  }

  /// Starts the shared stateless server and the idle-session reaper.
  func start() async throws {
    try await makeServer().start(transport: stateless)
    Task { await reapIdleSessions() }
  }

  func handle(_ request: Vapor.Request) async -> Vapor.Response {
    Vapor.Response(await route(MCP.HTTPRequest(request)))
  }

  private func route(_ request: MCP.HTTPRequest) async -> MCP.HTTPResponse {
    if request.statelessProtocolVersion != nil {
      return await stateless.handleRequest(request)
    }

    if let id = request.value(forHeader: HTTPHeaderName.sessionID) {
      guard let session = sessions[id] else {
        return .error(statusCode: 404, .invalidRequest("Session not found"))
      }
      sessions[id]?.lastUsed = Date()
      sessions[id]?.inFlight += 1
      let response = await session.transport.handleRequest(request)
      if request.method == "DELETE", response.statusCode == 200 {
        sessions[id]?.inFlight -= 1
        await close(id)
        return response
      }
      return tracked(response) { await self.finished(id) }
    }

    guard request.method == "POST", Self.isInitialize(request.body) else {
      return .error(
        statusCode: 400,
        .invalidRequest("Missing Mcp-Session-Id; send initialize first")
      )
    }
    guard sessions.count + pendingSessions < Self.maxSessions else {
      return .error(statusCode: 503, .internalError("Too many sessions"))
    }
    pendingSessions += 1
    defer { pendingSessions -= 1 }

    let transport = StatefulHTTPServerTransport()
    let server: MCP.Server
    do {
      server = try await makeServer()
      try await server.start(transport: transport)
    } catch {
      return .error(statusCode: 500, .internalError("\(error)"))
    }

    let response = await transport.handleRequest(request)
    if let id = response.headers[HTTPHeaderName.sessionID] {
      sessions[id] = Session(server: server, transport: transport, inFlight: 1)
      return tracked(response) { await self.finished(id) }
    }
    await server.stop()
    return response
  }

  private static func isInitialize(_ body: Data?) -> Bool {
    guard
      let body,
      let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    else { return false }
    return message["method"] as? String == "initialize"
  }

  /// Calls `onEnd` once the response, or its SSE stream, has ended.
  private nonisolated func tracked(
    _ response: MCP.HTTPResponse,
    onEnd: @escaping @Sendable () async -> Void
  ) -> MCP.HTTPResponse {
    guard case .stream(let events) = response.body else {
      Task { await onEnd() }
      return response
    }
    let (forwarded, continuation) = AsyncThrowingStream<Data, Swift.Error>.makeStream()
    let forwarding = Task {
      do {
        for try await chunk in events { continuation.yield(chunk) }
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
      await onEnd()
    }
    continuation.onTermination = { _ in forwarding.cancel() }
    var copy = response
    copy.body = .stream(forwarded)
    return copy
  }

  private func finished(_ id: String) {
    sessions[id]?.inFlight -= 1
    sessions[id]?.lastUsed = Date()
  }

  private func close(_ id: String) async {
    await sessions.removeValue(forKey: id)?.server.stop()
  }

  /// Closes sessions with nothing in flight and no request for ten minutes.
  private func reapIdleSessions() async {
    while !Task.isCancelled {
      do {
        try await Task.sleep(for: .seconds(60))
      } catch {
        break
      }
      for id in Array(sessions.keys) {
        guard let session = sessions[id], session.inFlight == 0,
          Date().timeIntervalSince(session.lastUsed) > Self.idleTimeout
        else { continue }
        await close(id)
      }
    }
  }
}

// MARK: - Vapor adapters

extension MCP.HTTPRequest {
  /// Converts a Vapor request with a collected body into an MCP request.
  init(_ request: Vapor.Request) {
    self.init(
      method: request.method.rawValue,
      headerFields: request.headers.map { (name: $0.name, value: $0.value) },
      body: request.body.data.map { Data($0.readableBytesView) },
      path: request.url.path
    )
  }
}

extension Vapor.Response {
  /// Converts an MCP response, including SSE streams, into a Vapor response.
  convenience init(_ response: MCP.HTTPResponse) {
    var headers = HTTPHeaders()
    for (name, value) in response.headers {
      headers.add(name: name, value: value)
    }

    let body: Vapor.Response.Body
    switch response.body {
    case .empty:
      body = .empty
    case .data(let data):
      body = .init(data: data)
    case .stream(let events):
      body = .init(asyncStream: { writer in
        do {
          for try await chunk in events {
            try await writer.write(.buffer(ByteBuffer(bytes: chunk)))
          }
          try await writer.write(.end)
        } catch {
          try await writer.write(.error(error))
        }
      })
    }

    self.init(status: .init(statusCode: response.statusCode), headers: headers, body: body)
  }
}
