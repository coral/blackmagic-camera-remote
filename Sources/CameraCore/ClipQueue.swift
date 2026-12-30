import Foundation

/// A file on one of the camera's cards.
struct CameraClip: Codable, Hashable, Sendable {
  let mount: String
  let name: String
  let size: Int64
  let modified: String

  private static let forbidden = CharacterSet(charactersIn: "/\\:\0")

  /// Whether a name from the camera is safe to use in a path.
  static func valid(_ name: String) -> Bool {
    !name.isEmpty && !name.hasPrefix(".") && name.rangeOfCharacter(from: forbidden) == nil
  }
}

struct TransferJob: Codable, Sendable {
  let id: UUID
  let clip: CameraClip
  let folder: URL

  var partial: URL { folder.appendingPathComponent(".bm-\(id.uuidString).partial") }

  /// Opens the partial file and locks it, so that only one transfer writes to it.
  func openPartial() throws -> FileHandle {
    let descriptor = open(partial.path, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
      flock(descriptor, LOCK_EX | LOCK_NB) == 0
    else { throw URLError(.cannotOpenFile) }
    return file
  }

  /// Gives the complete partial file its name, numbered if that name is taken.
  func publish() throws -> URL {
    let files = FileManager.default
    let attributes = try files.attributesOfItem(atPath: partial.path)
    guard CameraClip.valid(clip.name), attributes[.type] as? FileAttributeType == .typeRegular,
      attributes[.size] as? Int64 == clip.size
    else { throw URLError(.cannotDecodeContentData) }
    let target = folder.appendingPathComponent(clip.name)
    let title = target.deletingPathExtension().lastPathComponent
    var url = target
    var index = 1
    while files.fileExists(atPath: url.path) {
      index += 1
      url = folder.appendingPathComponent("\(title) (\(index))")
        .appendingPathExtension(target.pathExtension)
    }
    try files.moveItem(at: partial, to: url)
    return url
  }
}

/// The clips seen on each card, and those still to copy.
struct ClipQueue: Codable {
  var known: [String: Set<CameraClip>] = [:]
  var jobs: [TransferJob] = []

  /// Queues new clips once two scans in a row agree on them. The first scan of
  /// a card only records what's there, so an existing library is never copied.
  mutating func scan(_ volumes: [String: [CameraClip]], previous: Set<CameraClip>, folder: URL) {
    for (mount, clips) in volumes.sorted(by: { $0.key < $1.key }) {
      guard let seen = known[mount] else {
        known[mount] = Set(clips)
        continue
      }
      for clip in clips where !seen.contains(clip) && previous.contains(clip) {
        if !jobs.contains(where: { $0.clip == clip }) {
          jobs.append(TransferJob(id: UUID(), clip: clip, folder: folder))
        }
        known[mount, default: []].insert(clip)
      }
    }
  }
}
