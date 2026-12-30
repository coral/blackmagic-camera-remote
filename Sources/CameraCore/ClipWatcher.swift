import Foundation
import Observation

/// Copies clips to a folder as the camera records them.
@MainActor @Observable
public final class ClipWatcher {
  public enum State: String {
    case connecting = "CONNECTING"
    case offline = "OFFLINE"
    case recording = "RECORDING"
    case noMedia = "NO MEDIA"
    case finalizing = "FINALIZING"
    case watching = "WATCHING"
  }

  private enum Setting {
    static let folder = "clipFolder"
    static let enabled = "watchClips"
    static func queue(_ address: String) -> String { "clipQueue." + address }
  }

  public private(set) var enabled = false
  public private(set) var folder: URL?
  public private(set) var state = State.connecting
  /// The clip being copied, and how much of it is done.
  public private(set) var filename: String?
  public private(set) var progress: Double = 0
  public private(set) var lastFile: URL?
  public private(set) var failure: String?
  public private(set) var scanError: String?
  /// Clips still to copy, including the current one.
  public var count: Int { queue.jobs.count }

  private var queue = ClipQueue()
  @ObservationIgnored private var monitor: Task<Void, Never>?
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var camera: Camera?
  /// The camera that the queue belongs to.
  @ObservationIgnored private var address = ""
  @ObservationIgnored private let configuration: () -> URLSessionConfiguration
  @ObservationIgnored private let defaults: UserDefaults

  public init(
    defaults: UserDefaults = .standard,
    configuration: @escaping () -> URLSessionConfiguration = { .ephemeral }
  ) {
    self.configuration = configuration
    self.defaults = defaults
    folder = defaults.url(forKey: Setting.folder)
    enabled = folder != nil && defaults.bool(forKey: Setting.enabled)
  }

  public func start(_ camera: Camera) {
    self.camera = camera
    if enabled { run() }
  }

  /// Sets where new clips go. Queued ones keep their folder.
  public func choose(_ folder: URL) {
    self.folder = folder
    lastFile = nil
    defaults.set(folder, forKey: Setting.folder)
  }

  public func enable(_ on: Bool) {
    guard on != enabled, folder != nil else { return }
    enabled = on
    defaults.set(on, forKey: Setting.enabled)
    if on {
      run()
    } else {
      stop()
      // Clips recorded while off aren't new when watching starts again.
      queue.known.removeAll()
      save()
    }
  }

  public func retry() {
    stop()
    if enabled { run() }
  }

  private func run() {
    guard let camera else { return }
    address = camera.address
    let saved = defaults.data(forKey: Setting.queue(address))
    queue = saved.flatMap { try? JSONDecoder().decode(ClipQueue.self, from: $0) } ?? ClipQueue()
    guard let client = MediaClient(address: address, configuration: configuration()) else {
      scanError = "Invalid address"
      return
    }
    state = .connecting
    monitor = Task { await watch(camera, client) }
  }

  private func stop() {
    monitor?.cancel()
    worker?.cancel()
    monitor = nil
    worker = nil
    filename = nil
    lastFile = nil
    failure = nil
    scanError = nil
    progress = 0
  }

  private func save() {
    guard !address.isEmpty, let bytes = try? JSONEncoder().encode(queue) else { return }
    defaults.set(bytes, forKey: Setting.queue(address))
  }

  /// Scans the cards after each recording, and now and then while idle.
  private func watch(_ camera: Camera, _ client: MediaClient) async {
    var wasRecording = false
    var previous: Set<CameraClip> = []
    var next = ContinuousClock.now
    while !Task.isCancelled {
      if camera.address != address {
        retry()
        return
      }
      if !camera.connected {
        state = .offline
        next = .now
      } else if camera.recording == true {
        state = .recording
        wasRecording = true
        previous = []
      } else if camera.recording == false, wasRecording || .now >= next {
        wasRecording = false
        do {
          let volumes = try await client.volumes()
          try Task.checkCancellation()
          guard camera.address == address, let folder else { continue }
          // Recording may have started during the scan.
          if camera.recording == false {
            let known = queue.known
            queue.scan(volumes, previous: previous, folder: folder)
            if queue.known != known { save() }
          }
          previous = Set(volumes.values.joined())
          let settling = previous.contains { queue.known[$0.mount]?.contains($0) != true }
          state = volumes.isEmpty ? .noMedia : settling ? .finalizing : .watching
          next = .now + .milliseconds(settling ? 650 : 4500)
          scanError = nil
        } catch {
          guard !Task.isCancelled else { return }
          scanError = error.localizedDescription
          next = .now + .seconds(5)
        }
      }
      // Copying runs beside the scans, so a long copy never delays them.
      if worker == nil, camera.connected, !queue.jobs.isEmpty {
        worker = Task { await copyQueued(from: camera, client) }
      }
      try? await Task.sleep(for: .milliseconds(250))
    }
  }

  private func copyQueued(from camera: Camera, _ client: MediaClient) async {
    var attempts = 0
    while !Task.isCancelled, camera.connected, camera.address == address,
      let job = queue.jobs.first
    {
      filename = job.clip.name
      failure = nil
      do {
        let file = try await client.transfer(job) { [weak self] bytes in
          Task { @MainActor in self?.report(bytes, for: job) }
        }
        // The file is in place, even if watching stopped in the meantime.
        queue.jobs.removeAll { $0.id == job.id }
        save()
        guard !Task.isCancelled else { return }
        lastFile = file
        progress = 0
        attempts = 0
      } catch {
        guard !Task.isCancelled else { return }
        failure = "Retrying · " + error.localizedDescription
        attempts = min(attempts + 1, 5)
        let retryAt = ContinuousClock.now + .seconds(1 << attempts)
        postpone(job)
        // If it was the only one, a clip queued during the wait goes first.
        while !Task.isCancelled, .now < retryAt, !postpone(job) {
          try? await Task.sleep(for: .milliseconds(250))
        }
      }
    }
    if !Task.isCancelled {
      worker = nil
      filename = nil
    }
  }

  private func report(_ bytes: Int64, for job: TransferJob) {
    guard queue.jobs.first?.id == job.id else { return }
    progress = Double(bytes) / Double(job.clip.size)
  }

  /// Moves the first job behind the others. Returns false if it is alone or has moved.
  @discardableResult
  private func postpone(_ job: TransferJob) -> Bool {
    guard queue.jobs.count > 1, queue.jobs.first?.id == job.id else { return false }
    queue.jobs.append(queue.jobs.removeFirst())
    save()
    return true
  }
}
