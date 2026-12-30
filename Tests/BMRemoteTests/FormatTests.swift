import Testing

@testable import BMRemote

@Test func changingResolution() throws {
  let pixels = ["width": 4096, "height": 1720]
  let option = try #require(
    FormatOption([
      "recordResolution": pixels, "sensorResolution": pixels, "frameRates": ["23.98", "60"],
      "codecs": ["BRaw:8_1"], "minOffSpeedFrameRate": 5, "maxOffSpeedFrameRate": 75,
    ]))
  var draft = FormatSelection(index: 0, codec: "ProRes:HQ", rate: "60", off: true, fps: 120)
  draft.select(1, option: option)
  #expect(draft.fps == 75)
  #expect(draft.rate == "60")
  #expect(draft.codec == "BRaw:8_1")
  #expect(draft.payload(for: option)["recordResolution"] as? [String: Int] == pixels)
  #expect(draft.payload(for: option)["sensorResolution"] as? [String: Int] == pixels)
  #expect(codecLabel(draft.codec) == "BRAW 8:1")
}
