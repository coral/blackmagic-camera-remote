import Foundation
import Testing

@testable import CameraCore

@Test func addressValidation() {
  #expect(
    CameraAPI.base(for: "coral-pocketcam.local")?.absoluteString
      == "http://coral-pocketcam.local/control/api/v1")
  #expect(
    CameraAPI.base(for: "https://camera.local:9443/")?.absoluteString
      == "https://camera.local:9443/control/api/v1")
  for invalid in ["", "http://", "10.0.1.153/path", "ftp://camera", "user:secret@camera"] {
    #expect(CameraAPI.base(for: invalid) == nil, "\(invalid)")
  }
}

@Test func sceneFiles() throws {
  #expect(try SceneFile.validated("desk new") == "desk new.cset")
  #expect(try SceneFile.validated("desk.cset") == "desk.cset")
  for invalid in ["", ".cset", "../x", "x\nInjected", "a:b", "x\"y"] {
    #expect(throws: InvalidSceneName.self) { try SceneFile.validated(invalid) }
  }
  #expect(InvalidSceneName().localizedDescription.contains("scene name"))

  #expect(SceneFile.title("desk.cset") == "desk")
  #expect(SceneFile.title("Desk.CSET") == "Desk")
  #expect(SceneFile.title("default") == "default")
  #expect(SceneFile.named("desk") == "desk.cset")
  #expect(SceneFile.named("Desk.CSET") == "Desk.cset")
}

@Test func failureMessages() {
  let explained = HTTPFailure(
    code: 501, path: "/video/ndFilter",
    body: Data(#"{"error": "ND Filter not implemented for this device"}"#.utf8))
  #expect(explained.localizedDescription == "ND Filter not implemented for this device")
  #expect(explained.isUnsupported)
  let plain = HTTPFailure(code: 403, path: "/video/iso", body: Data("<h1>Forbidden</h1>".utf8))
  #expect(plain.localizedDescription == "/video/iso · HTTP 403")
  #expect(!plain.isUnsupported)
}

@Test func eventLists() {
  let list = ["/audio/channel/0/level", "/audio/channel/1/available"]
  #expect(EventMessage.available(list) == Set(list))
  #expect(EventMessage.available(["events": list]) == Set(list))
  #expect(EventMessage.available(nil).isEmpty)
  #expect(Set(list).isSubset(of: Endpoint.audio(2)))
  #expect(!Endpoint.audio(1).contains(list[1]))
  #expect(Endpoint.audio(0).isEmpty)
}

@Test func eventMessages() throws {
  let request = try JSONSerialization.jsonObject(
    with: Data(EventMessage.subscribe(to: ["/video/iso", "/presets"]).utf8))
  let expected: JSON = [
    "type": "request",
    "data": ["action": "subscribe", "properties": ["/presets", "/video/iso"]] as JSON,
  ]
  #expect((request as? NSDictionary)?.isEqual(expected) == true)

  let response = EventMessage.values(
    in: .string(
      #"{"type":"response","data":{"action":"subscribe","success":true,"values":{"/video/iso":{"iso":400},"/media/active":null}}}"#
    ))
  #expect(response.object("/video/iso").int("iso") == 400)
  #expect(response["/media/active"] is NSNull)

  let event = EventMessage.values(
    in: .data(
      Data(
        #"{"type":"event","data":{"action":"propertyValueChanged","property":"/video/gain","value":{"gain":2}}}"#
          .utf8)))
  #expect(event.count == 1)
  #expect(event.object("/video/gain").int("gain") == 2)

  let opened = #"{"type":"event","data":{"action":"websocketOpened"}}"#
  #expect(EventMessage.values(in: .string(opened)).isEmpty)
  #expect(EventMessage.values(in: .string("not JSON")).isEmpty)
}

@Test func bonjourFlagRecords() {
  let txt = Data(
    ["connected device", "capabilities=cameraControl", "unique id=A"].flatMap {
      [UInt8($0.utf8.count)] + $0.utf8
    })
  #expect(Discovery.txt(txt) == ["capabilities": "cameraControl", "unique id": "A"])
}
