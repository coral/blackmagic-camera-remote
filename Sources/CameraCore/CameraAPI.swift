import Foundation

struct HTTPFailure: LocalizedError {
  let code: Int
  let path: String
  let message: String?

  init(code: Int, path: String, body: Data = Data()) {
    self.code = code
    self.path = path
    message = (try? JSONSerialization.jsonObject(with: body) as? JSON)?.text("error")
  }

  var errorDescription: String? { message ?? "\(path) · HTTP \(code)" }

  /// The camera answered, and it doesn't have this property.
  var isUnsupported: Bool { [404, 501].contains(code) }
}

struct CameraAPI: Sendable {
  let session: URLSession
  let base: URL

  static func base(for address: String) -> URL? {
    let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      var parts = URLComponents(string: address.contains("://") ? address : "http://" + address),
      ["http", "https"].contains(parts.scheme), parts.host?.isEmpty == false,
      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
      ["", "/"].contains(parts.path)
    else { return nil }
    parts.path = "/control/api/v1"
    return parts.url
  }

  func get(_ path: String) async throws -> Data { try await perform(request("GET", path)) }

  func send(_ method: String, _ path: String, json: Data? = nil) async throws {
    var request = request(method, path)
    if let json {
      request.httpBody = json
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    _ = try await perform(request)
  }

  func upload(_ bytes: Data, named file: String, to path: String) async throws {
    var request = request("POST", path, timeout: 15)
    request.httpBody = bytes
    request.setValue(
      "attachment; filename=\"\(file)\"", forHTTPHeaderField: "Content-Disposition")
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    _ = try await perform(request)
  }

  func eventSocket() -> URLSessionWebSocketTask {
    var parts = URLComponents(
      url: base.appendingPathComponent("event/websocket"), resolvingAgainstBaseURL: false)!
    parts.scheme = base.scheme == "https" ? "wss" : "ws"
    return session.webSocketTask(with: parts.url!)
  }

  private func request(_ method: String, _ path: String, timeout: TimeInterval = 4) -> URLRequest {
    var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: timeout)
    request.httpMethod = method
    return request
  }

  private func perform(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard (200..<300).contains(http.statusCode) else {
      let path = request.url?.path.replacingOccurrences(of: base.path, with: "") ?? ""
      throw HTTPFailure(code: http.statusCode, path: path, body: data)
    }
    return data
  }
}

/// Messages on the camera's notification websocket.
enum EventMessage {
  static func subscribe(to properties: Set<String>) throws -> String {
    let message: JSON = [
      "type": "request",
      "data": ["action": "subscribe", "properties": properties.sorted()] as JSON,
    ]
    return String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
  }

  /// The property values a message carries: the current value of everything
  /// subscribed to in a response, or the one that changed in an event.
  static func values(in message: URLSessionWebSocketTask.Message) -> JSON {
    let bytes: Data
    switch message {
    case .data(let data): bytes = data
    case .string(let text): bytes = Data(text.utf8)
    @unknown default: return [:]
    }
    let body = (try? JSONSerialization.jsonObject(with: bytes) as? JSON)?.object("data") ?? [:]
    if let values = body["values"] as? JSON { return values }
    guard let property = body.text("property"), let value = body["value"] else { return [:] }
    return [property: value]
  }

  /// The properties a camera can send events for, from its `/event/list`.
  static func available(_ list: Any?) -> Set<String> {
    Set(list as? [String] ?? (list as? JSON)?["events"] as? [String] ?? [])
  }
}
