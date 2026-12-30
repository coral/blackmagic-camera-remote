import Foundation

@testable import CameraCore

/// An HTTP server in memory. Each test uses its own host, so tests can run in parallel.
final class FakeCamera: @unchecked Sendable {
  struct Response {
    var status = 200
    var body = Data()
    var delay: TimeInterval = 0
    var headers: [String: String] = [:]

    static func json(_ text: String) -> Self { .init(body: Data(text.utf8)) }
    static func status(_ code: Int, delay: TimeInterval = 0) -> Self {
      .init(status: code, delay: delay)
    }
  }

  struct Request {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
    var json: JSON? { try? JSONSerialization.jsonObject(with: body) as? JSON }
  }

  let host: String
  private let lock = NSLock()
  private var log: [Request] = []
  /// Queued responses by "METHOD /path". The last one repeats.
  private var responses: [String: [Response]] = [
    "GET /system/product": [.json(#"{"productName":"Test"}"#)],
    "GET /transports/0/record": [.json(#"{"recording":false}"#)],
  ]

  init(_ responses: [String: [Response]] = [:], host: String = #function) {
    self.host = host.lowercased().filter(\.isLetter) + ".invalid"
    self.responses.merge(responses) { $1 }
    Self.register(self)
  }

  var requests: [Request] { lock.withLock { log } }
  var writes: [Request] { requests.filter { $0.method != "GET" } }
  func count(_ method: String, _ path: String) -> Int {
    requests.count { $0.method == method && $0.path == path }
  }

  func configuration() -> URLSessionConfiguration {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Interceptor.self]
    return config
  }

  /// A camera connected to this server.
  @MainActor func connect() async throws -> Camera {
    let camera = Camera { self.configuration() }
    camera.begin(host)
    try await wait { camera.connected }
    return camera
  }

  fileprivate func respond(to request: Request) -> Response {
    lock.withLock {
      log.append(request)
      let key = request.method + " " + request.path
      guard var queue = responses[key], let next = queue.first else {
        return .status(request.method == "GET" ? 501 : 204)
      }
      if queue.count > 1 { queue.removeFirst() }
      responses[key] = queue
      return next
    }
  }

  private static let registryLock = NSLock()
  nonisolated(unsafe) private static var registry: [String: FakeCamera] = [:]
  private static func register(_ server: FakeCamera) {
    registryLock.withLock { registry[server.host] = server }
  }
  fileprivate static func server(for host: String?) -> FakeCamera? {
    registryLock.withLock { registry[host ?? ""] }
  }
}

struct TimedOut: Error {}

@MainActor func wait(
  for limit: Duration = .seconds(3), until condition: () -> Bool
) async throws {
  let deadline = ContinuousClock.now + limit
  while !condition() {
    guard ContinuousClock.now < deadline else { throw TimedOut() }
    try await Task.sleep(for: .milliseconds(2))
  }
}

private final class Interceptor: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    guard let url = request.url, let server = FakeCamera.server(for: url.host) else {
      client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
      return
    }
    let response = server.respond(
      to: .init(
        method: request.httpMethod ?? "GET",
        path: url.path.replacingOccurrences(of: "/control/api/v1", with: ""),
        headers: request.allHTTPHeaderFields ?? [:], body: Self.body(of: request)))
    if response.delay > 0 { Thread.sleep(forTimeInterval: response.delay) }
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: url, statusCode: response.status, httpVersion: nil, headerFields: response.headers)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: response.body)
    client?.urlProtocolDidFinishLoading(self)
  }

  private static func body(of request: URLRequest) -> Data {
    guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
      data.append(contentsOf: buffer.prefix(count))
    }
    return data
  }
}
