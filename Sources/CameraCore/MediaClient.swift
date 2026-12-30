import Foundation

/// Lists and copies the files on the camera's cards, through its Web Media Manager.
final class MediaClient: Sendable {
  typealias Progress = @Sendable (Int64) -> Void

  private struct Entry: Decodable {
    let name: String
    let type: String
    let size: Int64?
    let mtime: String?
  }

  private static let extensions: Set = ["mov", "braw", "mp4", "mxf", "avi"]

  private let root: URL
  private let session: URLSession

  init?(address: String, configuration: URLSessionConfiguration = .ephemeral) {
    guard let base = CameraAPI.base(for: address),
      let root = URL(string: "/mounts/", relativeTo: base)?.absoluteURL
    else { return nil }
    self.root = root
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForRequest = 7
    session = URLSession(configuration: configuration)
  }

  deinit { session.invalidateAndCancel() }

  // MARK: Listing

  func volumes() async throws -> [String: [CameraClip]] {
    var result: [String: [CameraClip]] = [:]
    for mount in try await list(root)
    where mount.type == "directory" && CameraClip.valid(mount.name) {
      result[mount.name] = try await clips(mount.name)
    }
    return result
  }

  private func clips(_ mount: String) async throws -> [CameraClip] {
    guard CameraClip.valid(mount) else { throw URLError(.badURL) }
    return try await list(root.appendingPathComponent(mount, isDirectory: true)).compactMap {
      guard ["file", "media"].contains($0.type), CameraClip.valid($0.name),
        Self.extensions.contains(($0.name as NSString).pathExtension.lowercased()),
        let size = $0.size, size > 0
      else { return nil }
      return CameraClip(mount: mount, name: $0.name, size: size, modified: $0.mtime ?? "")
    }
  }

  private func list(_ url: URL) async throws -> [Entry] {
    let (data, response) = try await session.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.cannotOpenFile)
    }
    return try JSONDecoder().decode([Entry].self, from: data)
  }

  /// Whether the clip is still on its card, unchanged.
  private func has(_ clip: CameraClip) async throws -> Bool {
    try await clips(clip.mount).contains(clip)
  }

  // MARK: Copying

  /// Copies a clip, continuing an interrupted copy, and returns the finished file.
  func transfer(_ job: TransferJob, progress: @escaping Progress) async throws -> URL {
    let clip = job.clip
    guard try await has(clip) else { throw URLError(.fileDoesNotExist) }
    let file = try job.openPartial()
    defer { try? file.close() }
    let offset = Int64(try file.seekToEnd())
    guard offset <= clip.size else { throw URLError(.cannotDecodeContentData) }
    progress(offset)
    if offset < clip.size {
      try await download(clip, to: file, from: offset, progress)
      try file.synchronize()
    }
    try Task.checkCancellation()
    guard try await has(clip) else { throw URLError(.resourceUnavailable) }
    try Task.checkCancellation()
    return try job.publish()
  }

  private func download(
    _ clip: CameraClip, to file: FileHandle, from offset: Int64, _ progress: @escaping Progress
  ) async throws {
    var request = URLRequest(
      url: root.appendingPathComponent(clip.mount).appendingPathComponent(clip.name))
    if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
    let stream = FileStream(file: file, offset: offset, size: clip.size, progress: progress)
    do {
      try await stream.run(request, session: session)
    } catch let error as URLError
      where [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code)
    {
      try Task.checkCancellation()
      guard let url = ftpURL(for: clip), try await has(clip) else { throw error }
      try await resumeFTP(url, file: file, size: clip.size, progress: progress)
    }
  }

  func ftpURL(for clip: CameraClip) -> URL? {
    // FTP uses the device name (cfast1), HTTP the volume plus device (A013-cfast1).
    guard root.scheme == "http", root.port == nil || root.port == 80,
      let host = root.host, let device = clip.mount.split(separator: "-").last,
      device.wholeMatch(of: /[A-Za-z]+[0-9]*/) != nil, CameraClip.valid(clip.name)
    else { return nil }
    var parts = URLComponents()
    parts.scheme = "ftp"
    parts.host = host
    parts.path = "/" + device + "/" + clip.name
    return parts.url
  }

  /// Uses the system's curl for passive FTP. It inherits the locked descriptor,
  /// so it continues the same partial file without copying through memory.
  private func resumeFTP(
    _ url: URL, file: FileHandle, size: Int64, progress: Progress
  ) async throws {
    let offset = Int64(try file.seekToEnd())
    guard offset < size else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    process.arguments = [
      "-q", "--silent", "--fail", "--globoff", "--proto", "=ftp", "--noproxy", "*",
      "--ftp-skip-pasv-ip", "--connect-timeout", "5", "--speed-limit", "1024", "--speed-time", "7",
      "--max-filesize", String(size), "--continue-at", String(offset), url.absoluteString,
    ]
    process.standardOutput = file
    process.standardInput = FileHandle.nullDevice
    try Task.checkCancellation()
    try process.run()
    defer { if process.isRunning { process.terminate() } }
    while process.isRunning {
      try await Task.sleep(for: .milliseconds(150))
      progress(Int64(try file.offset()))
    }
    guard process.terminationStatus == 0, try file.offset() == UInt64(size) else {
      throw URLError(.networkConnectionLost)
    }
  }
}

/// Writes a response to a file as it arrives.
///
/// URLSession serializes the callbacks. Only its delegate queue touches the file
/// and byte count while the calling task awaits completion.
private final class FileStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let file: FileHandle
  private let size: Int64
  private let progress: MediaClient.Progress
  private var bytes: Int64
  private var lastProgress = ContinuousClock.now
  private var failure: Error?
  private var completion: CheckedContinuation<Void, Error>?

  init(file: FileHandle, offset: Int64, size: Int64, progress: @escaping MediaClient.Progress) {
    self.file = file
    self.size = size
    self.progress = progress
    bytes = offset
  }

  func run(_ request: URLRequest, session: URLSession) async throws {
    let task = session.dataTask(with: request)
    task.delegate = self
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        completion = continuation
        task.resume()
      }
    } onCancel: {
      task.cancel()
    }
  }

  /// Whether a response holds exactly the bytes that are missing.
  private func isExpected(_ response: URLResponse) -> Bool {
    guard let http = response as? HTTPURLResponse, http.expectedContentLength == size - bytes
    else { return false }
    return switch http.statusCode {
    case 200: bytes == 0
    case 206:
      http.value(forHTTPHeaderField: "Content-Range") == "bytes \(bytes)-\(size - 1)/\(size)"
    default: false
    }
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    if isExpected(response) {
      completionHandler(.allow)
    } else {
      failure = URLError(.badServerResponse)
      completionHandler(.cancel)
    }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard failure == nil else { return }
    do {
      guard data.count <= size - bytes else { throw URLError(.dataLengthExceedsMaximum) }
      try file.write(contentsOf: data)
      bytes += Int64(data.count)
      if lastProgress.duration(to: .now) >= .milliseconds(150) {
        lastProgress = .now
        progress(bytes)
      }
    } catch {
      failure = error
      dataTask.cancel()
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error = failure ?? error {
      completion?.resume(throwing: error)
    } else if bytes != size {
      completion?.resume(throwing: URLError(.networkConnectionLost))
    } else {
      completion?.resume()
    }
    completion = nil
  }
}
