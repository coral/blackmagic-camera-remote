import Foundation

enum Control {
  static let properties = [
    "/system/product", "/system/format", "/transports/0/record", "/transports/0/timecode",
    "/media/active", "/media/workingset", "/audio/channels", "/audio/supportedInputs",
    "/presets", "/presets/active", "/camera/power",
    "/lens/iris", "/lens/iris/description", "/lens/focus", "/lens/focus/description",
    "/lens/zoom", "/lens/zoom/description", "/video/iso", "/video/supportedISOs",
    "/video/gain", "/video/supportedGains", "/video/whiteBalance",
    "/video/whiteBalance/description",
    "/video/whiteBalanceTint", "/video/whiteBalanceTint/description", "/video/shutter",
    "/video/shutter/measurement", "/video/supportedShutters", "/video/autoExposure",
    "/video/ndFilter", "/video/ndFilterSelectable", "/video/supportedNDFilters",
    "/colorCorrection/lift", "/colorCorrection/gamma", "/colorCorrection/gain",
    "/colorCorrection/offset", "/colorCorrection/contrast", "/colorCorrection/color",
    "/colorCorrection/lumaContribution",
  ]
  static func audio(_ count: Int) -> [String] {
    (0..<min(max(count, 0), 64)).flatMap { channel in
      [
        "available", "input", "input/description", "level", "supportedInputs",
        "lowCutFilter", "padding", "phantomPower",
      ].map { "/audio/channel/\(channel)/" + $0 }
    }
  }

  static func base(_ raw: String) -> URL? {
    let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      var parts = URLComponents(string: address.contains("://") ? address : "http://" + address),
      ["http", "https"].contains(parts.scheme), parts.host?.isEmpty == false,
      parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
      ["", "/"].contains(parts.path)
    else { return nil }
    parts.path = "/control/api/v1"
    return parts.url
  }

  static func events(_ raw: Any?) -> Set<String> {
    Set(raw as? [String] ?? (raw as? [String: Any])?["events"] as? [String] ?? [])
  }

  static func file(_ name: String) throws -> String {
    let file = name.lowercased().hasSuffix(".cset") ? name : name + ".cset"
    guard file.count > 5,
      file.rangeOfCharacter(
        from: CharacterSet(charactersIn: "\"/:*?<>|\\")
          .union(.controlCharacters)) == nil
    else { throw URLError(.badURL) }
    return file
  }
}

struct HTTPFailure: LocalizedError {
  let code: Int
  let path: String
  var errorDescription: String? { "\(path) · HTTP \(code)" }
}

struct CameraAPI: Sendable {
  let session: URLSession
  let base: URL

  func request(
    _ path: String, method: String = "GET", bytes: Data? = nil,
    filename: String? = nil
  ) async throws -> Data {
    var req = URLRequest(
      url: base.appendingPathComponent(path), timeoutInterval: filename == nil ? 4 : 15)
    req.httpMethod = method
    req.httpBody = bytes
    if let filename {
      req.setValue(
        "attachment; filename=\"\(filename)\"", forHTTPHeaderField: "Content-Disposition")
      req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    } else if bytes != nil {
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await session.data(for: req)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard (200..<300).contains(http.statusCode) else {
      throw HTTPFailure(code: http.statusCode, path: path)
    }
    return data
  }
}

extension Control {
  static func validFormat(_ body: [String: Any], supported: Any?) -> Bool {
    guard body.count == (body["sensorResolution"] == nil ? 5 : 6),
      let codec = body["codec"] as? String,
      let rate = body["frameRate"] as? String,
      body["offSpeedEnabled"] is Bool,
      let speed = body["offSpeedFrameRate"] as? Int,
      let record = body["recordResolution"] as? [String: Int],
      body["sensorResolution"] == nil || body["sensorResolution"] is [String: Int],
      let rows = (supported as? [String: Any])?["supportedFormats"] as? [[String: Any]]
    else { return false }
    return rows.contains { row in
      guard row["recordResolution"] as? [String: Int] == record,
        row["sensorResolution"] as? [String: Int] == body["sensorResolution"] as? [String: Int],
        (row["codecs"] as? [String])?.contains(codec) == true,
        (row["frameRates"] as? [String])?.contains(rate) == true
      else { return false }
      guard let low = row["minOffSpeedFrameRate"] as? Int,
        let high = row["maxOffSpeedFrameRate"] as? Int
      else { return body["offSpeedEnabled"] as? Bool == false && speed == 0 }
      return speed >= low && speed <= high
    }
  }
}
