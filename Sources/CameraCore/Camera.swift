import Foundation
import Observation

@MainActor @Observable
public final class Camera {
  public internal(set) var data: [String: Any] = [:]
  public private(set) var timecode: String?
  public private(set) var connected = false
  public var error: String?
  public var address = UserDefaults.standard.string(forKey: "cameraAddress") ?? "10.0.1.153"
  public private(set) var devices: [String: String] = [:]
  public private(set) var recordingPending = false
  public private(set) var formatPending = false

  @ObservationIgnored private let discovery = Discovery()
  @ObservationIgnored private var ids: [String: String] = [:]
  @ObservationIgnored private var api: CameraAPI?
  @ObservationIgnored private var monitor: Task<Void, Never>?
  @ObservationIgnored private var stream: Task<Void, Never>?
  @ObservationIgnored private var refreshTask: Task<Void, Never>?
  @ObservationIgnored private var subscriptions: Set<String> = []
  @ObservationIgnored private var pending: [String: [String: Any]] = [:]
  @ObservationIgnored private var writing: Set<String> = []
  @ObservationIgnored private var revision: [String: Int] = [:]

  @ObservationIgnored private let configuration: () -> URLSessionConfiguration
  public init() { configuration = { .ephemeral } }
  init(configuration: @escaping () -> URLSessionConfiguration) {
    self.configuration = configuration
  }
  public func stop() {
    monitor?.cancel()
    monitor = nil
    clear()
  }

  public func start() {
    guard monitor == nil else { return }
    discovery.update = { [weak self] name, host, id in
      guard let self else { return }
      if let old = devices[name] { ids[old] = nil }
      devices[name] = host
      guard let host, let id else { return }
      ids[host] = id
      if host == address {
        UserDefaults.standard.set(id, forKey: "cameraID")
      } else if !connected, UserDefaults.standard.string(forKey: "cameraID") == id {
        connect(host)
      }
    }
    discovery.start()
    begin(address)
  }

  public func connect(_ address: String) {
    guard Control.base(address) != nil else {
      error = "Invalid address"
      return
    }
    UserDefaults.standard.set(address, forKey: "cameraAddress")
    UserDefaults.standard.set(ids[address], forKey: "cameraID")
    begin(address)
  }

  func begin(_ host: String) {
    monitor?.cancel()
    clear()
    address = host
    error = nil
    guard let base = Control.base(host) else {
      error = "Invalid address"
      return
    }
    monitor = Task {
      while !Task.isCancelled {
        let config = configuration()
        config.httpMaximumConnectionsPerHost = 4
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let client = CameraAPI(session: URLSession(configuration: config), base: base)
        api = client
        do {
          try await observe(client)
        } catch {
          guard current(client) else { return }
          clear()
          self.error = error.localizedDescription
          try? await Task.sleep(for: .seconds(3))
        }
      }
    }
  }

  private func clear() {
    api?.session.invalidateAndCancel()
    api = nil
    stream?.cancel()
    refreshTask?.cancel()
    subscriptions = []
    pending = [:]
    writing = []
    revision = [:]
    recordingPending = false
    formatPending = false
    connected = false
    data = [:]
    timecode = nil
  }

  private func current(_ client: CameraAPI) -> Bool {
    api?.session === client.session && !Task.isCancelled
  }

  private var paths: [String] {
    Control.properties
      + Control.audio((data["/audio/channels"] as? [String: Int])?["channels"] ?? 0)
  }

  private func observe(_ client: CameraAPI) async throws {
    let product = try await client.request("/system/product")
    guard current(client) else { return }
    guard let info = try JSONSerialization.jsonObject(with: product) as? [String: Any] else {
      throw URLError(.badServerResponse)
    }
    data["/system/product"] = info
    error = nil
    await refresh(["/audio/channels", "/event/list", "/system/supportedFormats"], client)
    await refresh(paths, client)
    guard current(client) else { return }
    connected = true
    stream = Task { await self.events(client) }
    var tick = 0
    while current(client) {
      try await Task.sleep(for: .seconds(subscriptions.isEmpty ? 1 : 3))
      _ = try await client.request("/system/product")
      guard current(client) else { return }
      tick += 1
      let missing = paths.filter {
        !subscriptions.contains($0) && (data[$0] != nil || $0 == "/transports/0/timecode")
      }
      if tick % 10 == 0 {
        await refresh(paths, client)
      } else if !missing.isEmpty {
        await refresh(missing, client)
      }
    }
  }

  private func refresh(_ fields: [String], _ client: CameraAPI) async {
    guard current(client) else { return }
    let versions = revision
    await withTaskGroup(of: (String, Data?).self) { group in
      for path in fields {
        group.addTask {
          do { return (path, try await client.request(path)) } catch let e as HTTPFailure
            where [404, 501].contains(e.code)
          { return (path, Data()) } catch { return (path, nil) }
        }
      }
      for await (path, raw) in group {
        guard current(client), versions[path] == revision[path], !writing.contains(path), let raw
        else { continue }
        if raw.isEmpty {
          if path == "/transports/0/timecode" {
            timecode = nil
          } else if data[path] != nil {
            data[path] = nil
          }
        } else if let value = try? JSONSerialization.jsonObject(
          with: raw, options: .fragmentsAllowed)
        {
          if path == "/transports/0/timecode" {
            timecode = (value as? [String: Any])?["display"] as? String
          } else if (data[path] as? NSObject)?.isEqual(value) != true {
            data[path] = value
          }
        }
      }
    }
  }

  private func events(_ client: CameraAPI) async {
    var parts = URLComponents(
      url: client.base.appendingPathComponent("event/websocket"), resolvingAgainstBaseURL: false)!
    parts.scheme = parts.scheme == "https" ? "wss" : "ws"
    guard let url = parts.url else { return }
    while current(client) {
      let socket = client.session.webSocketTask(with: url)
      socket.resume()
      do {
        let wanted = Set(paths).intersection(Control.events(data["/event/list"]))
        guard !wanted.isEmpty else { throw URLError(.unsupportedURL) }
        let message = try JSONSerialization.data(
          withJSONObject: [
            "type": "request",
            "data": ["action": "subscribe", "properties": wanted.sorted()] as [String: Any],
          ] as [String: Any])
        try await socket.send(.string(String(decoding: message, as: UTF8.self)))
        while current(client) {
          let bytes: Data
          switch try await socket.receive() {
          case .data(let b): bytes = b
          case .string(let s): bytes = Data(s.utf8)
          @unknown default: continue
          }
          guard current(client),
            let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
            let body = root["data"] as? [String: Any]
          else { continue }
          if let values = body["values"] as? [String: Any] {
            subscriptions.formUnion(values.keys)
            for (path, value) in values where wanted.contains(path) { ingest(path, value) }
          } else if let path = body["property"] as? String, wanted.contains(path),
            let value = body["value"]
          {
            subscriptions.insert(path)
            ingest(path, value)
          }
        }
      } catch {}
      socket.cancel(with: .goingAway, reason: nil)
      guard current(client) else { return }
      subscriptions = []
      try? await Task.sleep(for: .seconds(4))
    }
  }

  func ingest(_ path: String, _ value: Any) {
    guard !writing.contains(path) else { return }
    revision[path, default: 0] += 1
    if path == "/transports/0/timecode" {
      timecode = (value as? [String: Any])?["display"] as? String
      return
    }
    if value is NSNull {
      data[path] = nil
      return
    }
    let changed = (data[path] as? NSObject)?.isEqual(value) != true
    guard changed else { return }
    data[path] = value
    if needsRefresh(path) { scheduleRefresh() }
  }

  private func needsRefresh(_ path: String) -> Bool {
    path.hasPrefix("/presets") || path.hasSuffix("/input") || path.hasSuffix("/description")
      || ["/system/format", "/audio/channels", "/video/autoExposure", "/video/shutter/measurement"]
        .contains(path)
  }

  private func scheduleRefresh() {
    guard let api else { return }
    refreshTask?.cancel()
    refreshTask = Task {
      try? await Task.sleep(for: .milliseconds(200))
      await refresh(paths, api)
    }
  }

  public func applyFormat(_ body: [String: Any]) {
    guard connected, let api, !formatPending, !recordingPending,
      (data["/transports/0/record"] as? [String: Any])?["recording"] as? Bool == false
    else { return }
    guard Control.validFormat(body, supported: data["/system/supportedFormats"]) else {
      error = "Unsupported format"
      return
    }
    error = nil
    formatPending = true
    let path = "/system/format"
    Task {
      guard current(api) else { return }
      do {
        _ = try await api.request(
          path, method: "PUT", bytes: JSONSerialization.data(withJSONObject: body))
      } catch {
        guard current(api) else { return }
        self.error = error.localizedDescription
      }
      guard current(api) else { return }
      revision[path, default: 0] += 1
      await refresh([path], api)
      if current(api) {
        formatPending = false
        scheduleRefresh()
      }
    }
  }

  public func put(_ path: String, _ body: [String: Any]) {
    if path == "/system/format" { return applyFormat(body) }
    guard connected, let api else { return }
    error = nil
    let original = data[path]
    // Immediate gesture feedback until the authoritative readback arrives.
    if path.hasPrefix("/colorCorrection/") || path.hasSuffix("/level") || path.hasPrefix("/lens/")
      || path.hasPrefix("/video/")
    {
      if var fields = original as? [String: Any] {
        fields.merge(body) { _, new in new }
        data[path] = fields
      }
    }
    if path.hasPrefix("/colorCorrection/") {
      pending[path, default: [:]].merge(body) { _, new in new }
    } else {
      pending[path] = body
    }
    guard writing.insert(path).inserted else { return }
    Task {
      while current(api), let payload = pending.removeValue(forKey: path) {
        do {
          _ = try await api.request(
            path, method: "PUT", bytes: JSONSerialization.data(withJSONObject: payload))
        } catch {
          guard current(api) else { return }
          self.error = error.localizedDescription
          data[path] = original
          pending[path] = nil
          break
        }
        try? await Task.sleep(for: .milliseconds(35))
      }
      guard current(api) else { return }
      writing.remove(path)
      revision[path, default: 0] += 1
      if needsRefresh(path) { scheduleRefresh() }
      await refresh(
        ["/video/iso", "/video/gain"].contains(path) ? ["/video/iso", "/video/gain"] : [path], api)
    }
  }

  public func record(_ enabled: Bool) {
    guard connected, !recordingPending, !formatPending || !enabled, let api else { return }
    recordingPending = true
    error = nil
    Task {
      do {
        let target = enabled ? "/transports/0/record" : "/transports/0/stop"
        do { _ = try await api.request(target, method: "POST") } catch let e as HTTPFailure
          where [404, 405, 501].contains(e.code)
        {
          _ = try await api.request(
            "/transports/0/record", method: "PUT",
            bytes: JSONSerialization.data(withJSONObject: ["recording": enabled]))
        }
      } catch {
        if current(api) { self.error = error.localizedDescription }
      }
      await refresh(["/transports/0/record"], api)
      if current(api) { recordingPending = false }
    }
  }

  public func action(_ path: String) { command(path, method: "PUT") }
  public func save(_ name: String) { command("/presets", method: "PUT", name: name) }
  public func delete(_ name: String) { command("/presets", method: "DELETE", name: name) }
  public func upload(_ name: String, _ bytes: Data) {
    command("/presets", method: "POST", name: name, bytes: bytes)
  }

  private func command(_ path: String, method: String, name: String? = nil, bytes: Data? = nil) {
    guard connected, let api else { return }
    error = nil
    Task {
      do {
        let file = try name.map(Control.file)
        let route = bytes == nil ? path + (file.map { "/" + $0 } ?? "") : path
        _ = try await api.request(
          route, method: method, bytes: bytes, filename: bytes == nil ? nil : file)
        if current(api) { scheduleRefresh() }
      } catch {
        if current(api) { self.error = error.localizedDescription }
      }
    }
  }

  public func download(_ name: String) async throws -> Data {
    guard connected, let api else { throw URLError(.notConnectedToInternet) }
    return try await api.request("/presets/" + Control.file(name))
  }
}
