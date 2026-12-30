import Foundation
import Observation

/// A connection to one camera, and the last state it reported.
///
/// `data` holds the latest value of each REST property by path. A property the
/// camera doesn't support is absent, which is how the interface decides what to show.
@MainActor @Observable
public final class Camera {
  public private(set) var data: JSON = [:]
  /// The reported timecode, which keeps running between reports.
  public private(set) var displayClock = TimecodeClock()
  public private(set) var connected = false
  public private(set) var address =
    UserDefaults.standard.string(forKey: Setting.address) ?? "10.0.1.153"
  /// Addresses of cameras found with Bonjour, by name.
  public private(set) var devices: [String: String] = [:]
  public private(set) var recordingPending = false
  public private(set) var formatPending = false
  public var error: String?

  private enum Setting {
    static let address = "cameraAddress"
    static let id = "cameraID"
  }

  @ObservationIgnored private let configuration: () -> URLSessionConfiguration
  @ObservationIgnored private let discovery = Discovery()
  @ObservationIgnored private var ids: [String: String] = [:]
  @ObservationIgnored private var api: CameraAPI?
  @ObservationIgnored private var monitor: Task<Void, Never>?
  @ObservationIgnored private var stream: Task<Void, Never>?
  @ObservationIgnored private var refreshTask: Task<Void, Never>?
  /// Reads the timecode once more when its events stop.
  @ObservationIgnored private var quietCheck: Task<Void, Never>?
  /// Properties the camera currently sends events for. The rest are polled.
  @ObservationIgnored private var subscriptions: Set<String> = []
  /// Bodies waiting for the write in progress on the same path.
  @ObservationIgnored private var pending: [String: JSON] = [:]
  @ObservationIgnored private var writing: Set<String> = []
  /// Counts events and writes per path, to discard reads that began before them.
  @ObservationIgnored private var revision: [String: Int] = [:]

  public convenience init() { self.init { .ephemeral } }

  init(configuration: @escaping () -> URLSessionConfiguration) {
    self.configuration = configuration
  }

  // MARK: Connection

  public func start() {
    guard monitor == nil else { return }
    discovery.update = { [weak self] in self?.discovered($0, at: $1, id: $2) }
    discovery.start()
    begin(address)
  }

  public func stop() {
    discovery.stop()
    monitor?.cancel()
    monitor = nil
    clear()
  }

  public func connect(_ address: String) {
    guard CameraAPI.base(for: address) != nil else {
      error = "Invalid address"
      return
    }
    UserDefaults.standard.set(address, forKey: Setting.address)
    UserDefaults.standard.set(ids[address], forKey: Setting.id)
    begin(address)
  }

  /// Follows the last camera by its ID when its address changes.
  private func discovered(_ name: String, at host: String?, id: String?) {
    if let old = devices[name] { ids[old] = nil }
    devices[name] = host
    guard let host, let id else { return }
    ids[host] = id
    if host == address {
      UserDefaults.standard.set(id, forKey: Setting.id)
    } else if !connected, UserDefaults.standard.string(forKey: Setting.id) == id {
      connect(host)
    }
  }

  func begin(_ address: String) {
    monitor?.cancel()
    clear()
    self.address = address
    error = nil
    guard let base = CameraAPI.base(for: address) else {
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
    quietCheck?.cancel()
    subscriptions = []
    pending = [:]
    writing = []
    revision = [:]
    recordingPending = false
    formatPending = false
    connected = false
    data = [:]
    displayClock = TimecodeClock()
  }

  /// Whether the connection is still in use. Check after every suspension.
  private func current(_ client: CameraAPI) -> Bool {
    api?.session === client.session && !Task.isCancelled
  }

  private func report(_ error: Error, from client: CameraAPI) {
    if current(client) { self.error = error.localizedDescription }
  }

  // MARK: Reading

  private var livePaths: [String] { Endpoint.live + Endpoint.audio(audioChannels) }
  private var allPaths: [String] { livePaths + Endpoint.occasional }

  /// Loads everything, then keeps it current until the camera stops answering.
  private func observe(_ client: CameraAPI) async throws {
    let product = try await client.get(Endpoint.product)
    guard current(client) else { return }
    guard let info = try JSONSerialization.jsonObject(with: product) as? JSON else {
      throw URLError(.badServerResponse)
    }
    store(info, at: Endpoint.product)
    error = nil
    await refresh([Endpoint.audioChannels], client)
    await refresh(allPaths, client)
    guard current(client) else { return }
    connected = true
    stream = Task { await followEvents(client) }
    var tick = 0
    while current(client) {
      try await Task.sleep(for: .seconds(subscriptions.isEmpty ? 1 : 3))
      _ = try await client.get(Endpoint.product)
      guard current(client) else { return }
      tick += 1
      if tick % 10 == 0 {
        await refresh(allPaths, client)
      } else {
        await refresh(
          livePaths.filter {
            !subscriptions.contains($0) && (data[$0] != nil || $0 == Endpoint.timecode)
          }, client)
      }
    }
  }

  private func refresh(_ paths: [String], _ client: CameraAPI) async {
    guard current(client), !paths.isEmpty else { return }
    let versions = revision
    await withTaskGroup(of: (path: String, raw: Data?).self) { group in
      for path in paths {
        group.addTask {
          do {
            return (path, try await client.get(path))
          } catch let failure as HTTPFailure where failure.isUnsupported {
            return (path, Data())
          } catch {
            return (path, nil)
          }
        }
      }
      for await (path, raw) in group {
        guard current(client), versions[path] == revision[path], !writing.contains(path), let raw
        else { continue }
        if raw.isEmpty {
          store(nil, at: path)
        } else if let value = try? JSONSerialization.jsonObject(
          with: raw, options: .fragmentsAllowed)
        {
          store(value, at: path)
        }
      }
    }
  }

  private func scheduleRefresh() {
    guard let api else { return }
    refreshTask?.cancel()
    refreshTask = Task {
      try? await Task.sleep(for: .milliseconds(200))
      await refresh(allPaths, api)
    }
  }

  private var availableEvents: Set<String> {
    EventMessage.available(data[Endpoint.eventList]).intersection(allPaths)
  }

  private func followEvents(_ client: CameraAPI) async {
    while current(client) {
      // The first request for the list may have failed.
      if availableEvents.isEmpty { await refresh([Endpoint.eventList], client) }
      let wanted = availableEvents
      if !wanted.isEmpty { try? await listen(to: wanted, client) }
      guard current(client) else { return }
      subscriptions = []
      try? await Task.sleep(for: .seconds(4))
    }
  }

  private func listen(to wanted: Set<String>, _ client: CameraAPI) async throws {
    let socket = client.eventSocket()
    socket.resume()
    defer { socket.cancel(with: .goingAway, reason: nil) }
    try await socket.send(.string(EventMessage.subscribe(to: wanted)))
    while current(client) {
      let message = try await socket.receive()
      guard current(client) else { return }
      for (path, value) in EventMessage.values(in: message) where wanted.contains(path) {
        subscriptions.insert(path)
        ingest(path, value)
      }
    }
  }

  func ingest(_ path: String, _ value: Any) {
    guard !writing.contains(path) else { return }
    revision[path, default: 0] += 1
    if store(value, at: path), Endpoint.affectsOthers(path) { scheduleRefresh() }
  }

  /// Stores a reported value, or removes it for nil and JSON null. Returns
  /// whether `data` changed.
  @discardableResult
  private func store(_ value: Any?, at path: String) -> Bool {
    let value = value is NSNull ? nil : value
    if path == Endpoint.timecode {
      storeTimecode((value as? JSON)?.text("display"))
      return false
    }
    let old = data[path]
    if value == nil && old == nil || (old as? NSObject)?.isEqual(value) == true { return false }
    if path == Endpoint.format {
      quietCheck?.cancel()
      displayClock.restart(rate: (value as? JSON)?.text("frameRate"))
    }
    data[path] = value
    return true
  }

  private func storeTimecode(_ text: String?) {
    let subscribed = subscriptions.contains(Endpoint.timecode)
    displayClock.receive(
      text, rate: obj(Endpoint.format).text("frameRate"), polling: !subscribed)
    quietCheck?.cancel()
    guard displayClock.running, subscribed, let api else { return }
    // A stopped transport may simply go silent. Confirm the final frame once.
    let deadline = displayClock.expires
    quietCheck = Task {
      do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
      await refresh([Endpoint.timecode], api)
    }
  }

  // MARK: Writing

  /// Writes a property. While one write to a path is in progress, later ones
  /// combine, so a drag sends its latest value and not every step.
  /// Use `apply` for the recording format.
  public func put(_ path: String, _ body: JSON) {
    guard connected, let api else { return }
    error = nil
    let original = data[path]
    if Endpoint.showsWritesImmediately(path), let fields = original as? JSON {
      data[path] = fields.merging(body) { $1 }
    }
    let queued = Endpoint.mergesWrites(path) ? pending[path] ?? [:] : [:]
    pending[path] = queued.merging(body) { $1 }
    guard writing.insert(path).inserted else { return }
    Task { await write(path, confirmed: original, api) }
  }

  private func write(_ path: String, confirmed: Any?, _ client: CameraAPI) async {
    var confirmed = confirmed
    while current(client), let body = pending.removeValue(forKey: path) {
      do {
        try await client.send("PUT", path, json: encoded(body))
        if let fields = confirmed as? JSON { confirmed = fields.merging(body) { $1 } }
      } catch {
        guard current(client) else { return }
        report(error, from: client)
        pending[path] = nil
        store(confirmed, at: path)
        break
      }
      try? await Task.sleep(for: .milliseconds(35))
    }
    guard current(client) else { return }
    writing.remove(path)
    revision[path, default: 0] += 1
    if Endpoint.affectsOthers(path) { scheduleRefresh() }
    let exposure = [Endpoint.iso, Endpoint.gain]
    await refresh(exposure.contains(path) ? exposure : [path], client)
  }

  /// Changes the recording format, replacing settings that the selected
  /// resolution doesn't support.
  public func apply(_ selection: FormatSelection) {
    guard canChangeFormat, let api else { return }
    let formats = formats
    guard formats.indices.contains(selection.index) else {
      error = "Unsupported format"
      return
    }
    let option = formats[selection.index]
    let body = selection.conformed(to: option).body(for: option)
    error = nil
    formatPending = true
    Task {
      do {
        try await api.send("PUT", Endpoint.format, json: encoded(body))
      } catch { report(error, from: api) }
      guard current(api) else { return }
      revision[Endpoint.format, default: 0] += 1
      await refresh([Endpoint.format], api)
      guard current(api) else { return }
      formatPending = false
      scheduleRefresh()
    }
  }

  public func record(_ enabled: Bool) {
    guard canRecord(enabled), let api else { return }
    recordingPending = true
    error = nil
    Task {
      do {
        do {
          try await api.send("POST", enabled ? Endpoint.record : Endpoint.stop)
        } catch let failure as HTTPFailure where [404, 405, 501].contains(failure.code) {
          // Older firmware only has the deprecated PUT.
          try await api.send("PUT", Endpoint.record, json: encoded(["recording": enabled]))
        }
      } catch { report(error, from: api) }
      await refresh([Endpoint.record], api)
      if current(api) { recordingPending = false }
    }
  }

  public func recall(_ preset: String) { put(Endpoint.activePreset, ["preset": preset]) }

  /// Triggers an endpoint that takes no value, such as auto focus.
  public func action(_ path: String) { command { try await $0.send("PUT", path) } }

  public func save(_ name: String) {
    command { try await $0.send("PUT", SceneFile.path(name)) }
  }

  public func delete(_ name: String) {
    command { try await $0.send("DELETE", SceneFile.path(name)) }
  }

  public func upload(_ name: String, _ bytes: Data) {
    command {
      try await $0.upload(bytes, named: SceneFile.validated(name), to: Endpoint.presets)
    }
  }

  public func download(_ name: String) async throws -> Data {
    guard connected, let api else { throw URLError(.notConnectedToInternet) }
    return try await api.get(SceneFile.path(name))
  }

  private func command(_ operation: @escaping @Sendable (CameraAPI) async throws -> Void) {
    guard connected, let api else { return }
    error = nil
    Task {
      do {
        try await operation(api)
        if current(api) { scheduleRefresh() }
      } catch { report(error, from: api) }
    }
  }

  private func encoded(_ body: JSON) throws -> Data {
    try JSONSerialization.data(withJSONObject: body)
  }
}
