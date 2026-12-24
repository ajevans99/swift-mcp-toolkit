import Foundation
import MCPToolkit

extension Resource.Content {
  /// The text of a text resource, or `nil` for a binary resource.
  var textValue: String? {
    if case .text(let text) = body { return text }
    return nil
  }

  /// The bytes of a binary resource, or `nil` for a text resource.
  var blobData: Data? {
    if case .blob(let data) = body { return data }
    return nil
  }
}
