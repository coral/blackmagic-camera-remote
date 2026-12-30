import Foundation
import Testing

@testable import CameraCore

@Test func addressValidation() {
  #expect(
    Control.base("coral-pocketcam.local")?.absoluteString
      == "http://coral-pocketcam.local/control/api/v1")
  #expect(
    Control.base("https://camera.local:9443/")?.absoluteString
      == "https://camera.local:9443/control/api/v1")
  #expect(Control.base("http://") == nil)
  #expect(Control.base("10.0.1.153/path") == nil)
  #expect(Control.base("ftp://camera") == nil)
}

@Test func presets() throws {
  #expect(try Control.file("desk new") == "desk new.cset")
  #expect(try Control.file("desk.cset") == "desk.cset")
  for invalid in ["", ".cset", "../x", "x\nInjected", "a:b", "x\"y"] {
    #expect(throws: URLError.self) { try Control.file(invalid) }
  }
}

@Test func eventForms() {
  let list = ["/audio/channel/0/level", "/audio/channel/1/available"]
  #expect(Control.events(list) == Control.events(["events": list]))
  #expect(Set(list).isSubset(of: Control.audio(2)))
  #expect(!Control.audio(1).contains(list[1]))
  #expect(Control.audio(0).isEmpty)
}

@MainActor @Test func cameraEvents() {
  let camera = Camera()
  camera.ingest(
    "/video/shutter",
    ["continuousShutterAutoExposure": false, "shutterAngle": 18000] as [String: Any])
  #expect((camera.data["/video/shutter"] as? [String: Any])?["shutterAngle"] as? Int == 18000)
  camera.ingest("/video/iso", ["iso": 500])
  camera.ingest("/video/iso", ["iso": 1250])
  #expect((camera.data["/video/iso"] as? [String: Int])?["iso"] == 1250)
  camera.ingest("/video/iso", NSNull())
  #expect(camera.data["/video/iso"] == nil)
  camera.put("/video/gain", ["gain": 2])
  #expect(camera.data["/video/gain"] == nil)
}

@Test func bonjourFlagRecords() {
  let txt = Data(
    ["connected device", "capabilities=cameraControl", "unique id=A"].flatMap {
      [UInt8($0.utf8.count)] + $0.utf8
    })
  #expect(Discovery.txt(txt) == ["capabilities": "cameraControl", "unique id": "A"])
}
