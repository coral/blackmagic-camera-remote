import Foundation
import Testing

@testable import CameraCore

private final class FakeCamera: URLProtocol, @unchecked Sendable {
  static let requests = Log()
  final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var entries = [URLRequest]()
    func append(_ r: URLRequest) { lock.withLock { entries.append(r) } }
    var writes: [URLRequest] { lock.withLock { entries.filter { $0.httpMethod != "GET" } } }
  }
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    var logged = request
    if let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var bytes = [UInt8](repeating: 0, count: 1024)
      let n = stream.read(&bytes, maxLength: 1024)
      logged.httpBody = Data(bytes.prefix(max(n, 0)))
    }
    Self.requests.append(logged)
    let url = request.url!
    var response = Data()
    var status = 204
    if request.httpMethod == "GET" {
      status = 200
      switch url.lastPathComponent {
      case "supportedFormats":
        response = Data(
          #"{"supportedFormats":[{"recordResolution":{"height":2160,"width":3840},"sensorResolution":{"height":2160,"width":3840},"codecs":["BRaw:8_1"],"frameRates":["59.94"],"minOffSpeedFrameRate":5,"maxOffSpeedFrameRate":60}]}"#
            .utf8)
      case "format": response = Data(#"{"codec":"BRaw:8_1"}"#.utf8)
      case "product": response = Data(#"{"productName":"Test"}"#.utf8)
      case "record": response = Data(#"{"recording":false}"#.utf8)
      case "desk new.cset": response = Data([1, 2, 3])
      default: status = 501
      }
    } else if url.lastPathComponent == "stop" {
      status = 405
    }
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: response)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@MainActor @Test func cameraWorkflow() async throws {
  let camera = Camera {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [FakeCamera.self]
    return config
  }
  camera.begin("test.invalid")
  defer { camera.stop() }
  for _ in 0..<100 where !camera.connected { try await Task.sleep(for: .milliseconds(20)) }
  try #require(camera.connected)
  camera.record(true)
  camera.record(true)
  for _ in 0..<100 where camera.recordingPending { try await Task.sleep(for: .milliseconds(10)) }
  camera.record(false)
  for _ in 0..<100 where camera.recordingPending { try await Task.sleep(for: .milliseconds(10)) }
  for i in 1...100 { camera.put("/video/gain", ["gain": i]) }
  camera.save("desk new")
  camera.upload("desk new", Data([1, 2, 3]))
  camera.delete("desk new")
  let content = try await camera.download("desk new")
  #expect(content == Data([1, 2, 3]))
  try await Task.sleep(for: .milliseconds(250))
  let writes = FakeCamera.requests.writes
  #expect(
    writes.prefix(3).map { $0.httpMethod! + " " + $0.url!.lastPathComponent } == [
      "POST record", "POST stop", "PUT record",
    ])
  let gain = writes.filter { $0.url?.lastPathComponent == "gain" }
  #expect(gain.count == 1)
  let payload = try #require(gain.first?.httpBody)
  #expect(try JSONDecoder().decode([String: Int].self, from: payload)["gain"] == 100)
  #expect(
    writes.contains {
      $0.value(forHTTPHeaderField: "Content-Disposition")
        == "attachment; filename=\"desk new.cset\""
    })
  #expect(
    Set(writes.filter { $0.url?.lastPathComponent == "desk new.cset" }.compactMap(\.httpMethod))
      == ["PUT", "DELETE"])

  let size = ["width": 3840, "height": 2160]
  let body: [String: Any] = [
    "codec": "BRaw:8_1", "frameRate": "59.94", "offSpeedEnabled": false,
    "offSpeedFrameRate": 60, "recordResolution": size, "sensorResolution": size,
  ]
  camera.ingest("/transports/0/record", ["recording": true])
  camera.applyFormat(body)
  #expect(!camera.formatPending)
  camera.ingest("/transports/0/record", ["recording": false])
  for key in body.keys {
    var incomplete = body
    incomplete[key] = nil
    camera.applyFormat(incomplete)
    #expect(!camera.formatPending)
  }
  for (field, value) in [
    "codec": "Invalid", "frameRate": "24", "offSpeedFrameRate": 61,
    "sensorResolution": ["width": 1920, "height": 1080],
  ] as [String: Any] {
    var invalid = body
    invalid[field] = value
    camera.applyFormat(invalid)
    #expect(!camera.formatPending)
  }
  camera.data["/system/format"] = nil
  camera.applyFormat(body)
  camera.applyFormat(body)
  #expect(camera.formatPending)
  for _ in 0..<100 where camera.formatPending { try await Task.sleep(for: .milliseconds(10)) }
  let formats = FakeCamera.requests.writes.filter { $0.url?.lastPathComponent == "format" }
  #expect(formats.count == 1)
  #expect(formats.first?.httpMethod == "PUT")
  let bytes = try #require(formats.first?.httpBody)
  #expect(try (JSONSerialization.jsonObject(with: bytes) as? NSDictionary)?.isEqual(body) == true)
  #expect((camera.data["/system/format"] as? [String: String])?["codec"] == "BRaw:8_1")
}
