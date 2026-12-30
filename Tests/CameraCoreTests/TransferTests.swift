import Foundation
import Testing

@testable import CameraCore

private func temporaryFolder() throws -> URL {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  return folder
}

private func names(in folder: URL) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}

/// Records clips on a server that lists no files at first, with a watcher copying to `folder`.
@MainActor private func record(
  on server: FakeCamera, into folder: URL, then check: (ClipWatcher) async throws -> Void
) async throws {
  let camera = try await server.connect()
  let suite = UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  let watcher = ClipWatcher(defaults: defaults, configuration: server.configuration)
  defer {
    watcher.enable(false)
    camera.stop()
    defaults.removePersistentDomain(forName: suite)
  }
  watcher.start(camera)
  watcher.choose(folder)
  watcher.enable(true)
  try await wait { watcher.state == .watching }
  camera.ingest(Endpoint.record, ["recording": true])
  try await wait { watcher.state == .recording }
  camera.ingest(Endpoint.record, ["recording": false])
  try await check(watcher)
}

@Test func queuesSettledClips() throws {
  let folder = URL(filePath: "/tmp")
  let clips = (1...4).map {
    CameraClip(mount: "A-cfast1", name: "C\($0).braw", size: 10, modified: "t")
  }
  var queue = ClipQueue()
  queue.scan(["A-cfast1": [clips[0]]], previous: [], folder: folder)
  queue.scan(["A-cfast1": clips], previous: Set(clips.prefix(3)), folder: folder)
  #expect(queue.jobs.map(\.clip) == Array(clips[1...2]))
  queue = try JSONDecoder().decode(ClipQueue.self, from: JSONEncoder().encode(queue))
  queue.scan(["A-cfast1": clips], previous: Set(clips), folder: folder)
  #expect(queue.jobs.map(\.clip) == Array(clips.dropFirst()))
}

@Test(arguments: ["", ".hidden", "../attack.braw", "a/b", "a\\b", "a:b", "a\0b", "a/\u{301}b"])
func rejectsUnsafeNames(name: String) { #expect(!CameraClip.valid(name)) }

@Test func publishesCompleteFiles() throws {
  let folder = try temporaryFolder()
  defer { try? FileManager.default.removeItem(at: folder) }
  let job = TransferJob(
    id: UUID(), clip: CameraClip(mount: "card", name: "test.mov", size: 2, modified: "t"),
    folder: folder)
  try Data([0]).write(to: folder.appendingPathComponent("test.mov"))
  try Data([1]).write(to: job.partial)
  #expect(throws: URLError.self) { try job.publish() }
  try Data([1, 2]).write(to: job.partial)
  let url = try job.publish()
  #expect(url.lastPathComponent == "test (2).mov")
  #expect(try Data(contentsOf: url) == Data([1, 2]))
  #expect(try Data(contentsOf: folder.appendingPathComponent("test.mov")) == Data([0]))
}

@Test func resumesTransfers() async throws {
  let server = FakeCamera([
    "GET /mounts/A-cfast1": [
      .json(#"[{"name":"my clip.mov","size":5,"mtime":"t","type":"file"}]"#)
    ],
    "GET /mounts/A-cfast1/my clip.mov": [
      .init(
        status: 206, body: Data([3, 4, 5]),
        headers: ["Content-Length": "3", "Content-Range": "bytes 2-4/5"])
    ],
  ])
  let folder = try temporaryFolder()
  defer { try? FileManager.default.removeItem(at: folder) }
  let job = TransferJob(
    id: UUID(), clip: CameraClip(mount: "A-cfast1", name: "my clip.mov", size: 5, modified: "t"),
    folder: folder)
  try Data([1, 2]).write(to: job.partial)
  let client = try #require(
    MediaClient(address: server.host, configuration: server.configuration()))
  #expect(client.ftpURL(for: job.clip)?.path == "/cfast1/my clip.mov")
  let result = try await client.transfer(job) { _ in }
  #expect(try Data(contentsOf: result) == Data([1, 2, 3, 4, 5]))
  #expect(server.requests.contains { $0.headers["Range"] == "bytes=2-" })
}

@MainActor @Test func copiesRecordedClips() async throws {
  let server = FakeCamera([
    "GET /mounts": [.json(#"[{"name":"A-cfast1","type":"directory"}]"#)],
    "GET /mounts/A-cfast1": [
      .json("[]"),
      .json(
        #"[{"name":"a.mov","size":2,"mtime":"t","type":"file"},{"name":"b.mov","size":3,"mtime":"t","type":"file"}]"#
      ),
    ],
    "GET /mounts/A-cfast1/a.mov": [.init(body: Data([1, 2]), headers: ["Content-Length": "2"])],
    "GET /mounts/A-cfast1/b.mov": [.init(body: Data([3, 4, 5]), headers: ["Content-Length": "3"])],
  ])
  let folder = try temporaryFolder()
  defer { try? FileManager.default.removeItem(at: folder) }
  try await record(on: server, into: folder) { watcher in
    try await wait { watcher.lastFile?.lastPathComponent == "b.mov" && watcher.count == 0 }
  }
  #expect(try names(in: folder) == ["a.mov", "b.mov"])
  #expect(try Data(contentsOf: folder.appendingPathComponent("a.mov")) == Data([1, 2]))
  #expect(server.writes.isEmpty)
}

@MainActor @Test func copiesOnceWhenStoppedAtTheEnd() async throws {
  let server = FakeCamera([
    "GET /mounts": [.json(#"[{"name":"A-cfast1","type":"directory"}]"#)],
    "GET /mounts/A-cfast1": [
      .json("[]"), .json(#"[{"name":"a.mov","size":2,"mtime":"t","type":"file"}]"#),
    ],
    // Slow enough to see the clip in the queue first.
    "GET /mounts/A-cfast1/a.mov": [
      .init(body: Data([1, 2]), delay: 0.1, headers: ["Content-Length": "2"])
    ],
  ])
  let folder = try temporaryFolder()
  defer { try? FileManager.default.removeItem(at: folder) }
  try await record(on: server, into: folder) { watcher in
    try await wait { watcher.count == 1 }
    // Hold the main actor until the copy is in place, so that the watcher stops
    // before it learns of it.
    let limit = Date.now + 3
    while try names(in: folder) != ["a.mov"], Date.now < limit { usleep(1000) }
    #expect(watcher.count == 1)
    watcher.enable(false)
    watcher.enable(true)
    try await wait { watcher.count == 0 }
    try await Task.sleep(for: .milliseconds(300))
  }
  #expect(try names(in: folder) == ["a.mov"])
}
