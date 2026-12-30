import Foundation
import Testing

@testable import CameraCore

@MainActor @Test func storesEvents() {
  let camera = Camera()
  camera.ingest(
    "/video/shutter", ["continuousShutterAutoExposure": false, "shutterAngle": 18000] as JSON)
  #expect(camera.obj("/video/shutter").int("shutterAngle") == 18000)
  camera.ingest(Endpoint.iso, ["iso": 500])
  camera.ingest(Endpoint.iso, ["iso": 1250])
  #expect(camera.obj(Endpoint.iso).int("iso") == 1250)
  camera.ingest(Endpoint.iso, NSNull())
  #expect(camera.data[Endpoint.iso] == nil)
  camera.ingest(Endpoint.timecode, ["display": "10:00:00:00"])
  #expect(camera.displayClock.display() == "10:00:00:00")
  #expect(camera.data[Endpoint.timecode] == nil)
}

@MainActor @Test func ignoresWritesWhileOffline() {
  let camera = Camera()
  camera.ingest(Endpoint.gain, ["gain": 0])
  camera.put(Endpoint.gain, ["gain": 2])
  #expect(camera.obj(Endpoint.gain).int("gain") == 0)
}

@MainActor @Test func remainingRecordTime() {
  let camera = Camera()
  func disk(_ time: Int, active: Bool? = nil) -> JSON {
    var disk: JSON = ["remainingRecordTime": time]
    disk["activeDisk"] = active
    return disk
  }
  #expect(camera.remainingRecordTime == nil)
  camera.ingest(Endpoint.activeMedia, ["workingsetIndex": 2])
  camera.ingest(Endpoint.workingSet, ["workingset": [NSNull(), disk(1), disk(2)]] as JSON)
  #expect(camera.remainingRecordTime == 2)
  camera.ingest(
    Endpoint.workingSet,
    ["workingset": [disk(3, active: true), disk(4, active: false), NSNull()]] as JSON)
  #expect(camera.remainingRecordTime == 3)
}

@MainActor @Test func recordingFallsBackToPut() async throws {
  let server = FakeCamera(["POST /transports/0/stop": [.status(405)]])
  let camera = try await server.connect()
  defer { camera.stop() }
  camera.record(true)
  #expect(!camera.canRecord(true))
  camera.record(true)
  try await wait { !camera.recordingPending }
  camera.record(false)
  try await wait { !camera.recordingPending }
  #expect(
    server.writes.map { $0.method + " " + $0.path } == [
      "POST /transports/0/record", "POST /transports/0/stop", "PUT /transports/0/record",
    ])
  #expect(server.writes.last?.json?["recording"] as? Bool == false)
  #expect(camera.error == nil)
}

@MainActor @Test func combinesQueuedWrites() async throws {
  let server = FakeCamera(["GET /colorCorrection/lift": [.json(#"{"red":0,"luma":0}"#)]])
  let camera = try await server.connect()
  defer { camera.stop() }
  for gain in 1...100 { camera.put(Endpoint.gain, ["gain": gain]) }
  camera.put("/colorCorrection/lift", ["red": 1])
  camera.put("/colorCorrection/lift", ["luma": 2])
  #expect(camera.obj("/colorCorrection/lift").int("red") == 1)
  try await wait { server.writes.count >= 2 }
  try await Task.sleep(for: .milliseconds(100))
  #expect(server.writes.count == 2)
  let gain = server.writes.first { $0.path == Endpoint.gain }?.json
  #expect(gain?.int("gain") == 100)
  let lift = server.writes.first { $0.path == "/colorCorrection/lift" }?.json
  #expect(lift?.int("red") == 1 && lift?.int("luma") == 2)
}

@MainActor @Test func failedWriteRestoresTheLastAcceptedValue() async throws {
  let path = "/colorCorrection/lift"
  let server = FakeCamera([
    // Reading fails after connecting, so that only the rollback decides the value.
    "GET " + path: [.json(#"{"red":0,"luma":0}"#), .status(500)],
    "PUT " + path: [.status(204, delay: 0.05), .status(403)],
  ])
  let camera = try await server.connect()
  defer { camera.stop() }
  camera.put(path, ["luma": 1])
  try await wait { server.count("PUT", path) == 1 }
  camera.put(path, ["luma": 2])
  #expect(camera.obj(path).int("luma") == 2)
  try await wait { camera.error != nil }
  #expect(server.count("PUT", path) == 2)
  #expect(camera.obj(path).int("luma") == 1)
  #expect(camera.obj(path).int("red") == 0)
}

@MainActor @Test func retriesTheEventList() async throws {
  let server = FakeCamera([
    "GET /event/list": [.status(500), .json(#"["/video/iso"]"#)]
  ])
  let camera = try await server.connect()
  defer { camera.stop() }
  try await wait { camera.data[Endpoint.eventList] != nil }
  #expect(EventMessage.available(camera.data[Endpoint.eventList]) == [Endpoint.iso])
}

@MainActor @Test func managesSceneFiles() async throws {
  let server = FakeCamera(["GET /presets/desk new.cset": [.init(body: Data([1, 2, 3]))]])
  let camera = try await server.connect()
  defer { camera.stop() }
  camera.save("desk new")
  camera.upload("desk new", Data([4, 5, 6]))
  camera.delete("desk new")
  #expect(try await camera.download("desk new") == Data([1, 2, 3]))
  try await wait { server.writes.count == 3 }
  let methods = server.writes.filter { $0.path == "/presets/desk new.cset" }.map(\.method)
  #expect(Set(methods) == ["PUT", "DELETE"])
  let upload = try #require(server.writes.first { $0.method == "POST" })
  #expect(upload.path == Endpoint.presets)
  #expect(upload.body == Data([4, 5, 6]))
  #expect(upload.headers["Content-Disposition"] == "attachment; filename=\"desk new.cset\"")

  camera.save("a/b")
  try await wait { camera.error != nil }
  #expect(camera.error?.contains("scene name") == true)
  #expect(server.writes.count == 3)
}

@MainActor @Test func changesFormatWhileIdle() async throws {
  let size = #"{"height":2160,"width":3840}"#
  let server = FakeCamera([
    "GET /system/supportedFormats": [
      .json(
        #"{"supportedFormats":[{"recordResolution":\#(size),"sensorResolution":\#(size),"codecs":["BRaw:8_1","BRaw:Q0"],"frameRates":["59.94"],"minOffSpeedFrameRate":5,"maxOffSpeedFrameRate":60}]}"#
      )
    ],
    "GET /system/format": [
      .json(
        #"{"codec":"BRaw:8_1","frameRate":"59.94","offSpeedEnabled":false,"offSpeedFrameRate":60,"recordResolution":\#(size),"sensorResolution":\#(size)}"#
      )
    ],
  ])
  let camera = try await server.connect()
  defer { camera.stop() }
  var selection = try #require(camera.formatSelection)
  selection.codec = "BRaw:Q0"

  camera.ingest(Endpoint.record, ["recording": true])
  camera.apply(selection)
  #expect(!camera.formatPending)
  camera.ingest(Endpoint.record, ["recording": false])

  var missing = selection
  missing.index = 1
  camera.apply(missing)
  #expect(!camera.formatPending)
  #expect(camera.error == "Unsupported format")

  camera.apply(selection)
  camera.apply(selection)
  #expect(camera.formatPending)
  #expect(!camera.canRecord(true) && camera.canRecord(false))
  try await wait { !camera.formatPending }
  #expect(server.writes.count == 1)
  #expect(server.writes.first?.method == "PUT")
  let expected: JSON = [
    "codec": "BRaw:Q0", "frameRate": "59.94", "offSpeedEnabled": false, "offSpeedFrameRate": 60,
    "recordResolution": ["width": 3840, "height": 2160],
    "sensorResolution": ["width": 3840, "height": 2160],
  ]
  #expect((server.writes.first?.json as? NSDictionary)?.isEqual(expected) == true)
}
