import Foundation
import Testing

@testable import CameraCore

private var cinema: JSON { ["width": 4096, "height": 1720] }
private var hd: JSON { ["width": 1920, "height": 1080] }

private var offSpeedRow: JSON {
  [
    "recordResolution": cinema, "sensorResolution": cinema, "frameRates": ["23.98", "60"],
    "codecs": ["BRaw:8_1", "BRaw:Q0"], "minOffSpeedFrameRate": 5, "maxOffSpeedFrameRate": 75,
    "resolutionDescriptor": ["description": "4K 2.4:1"],
  ]
}
private var plainRow: JSON {
  ["recordResolution": hd, "frameRates": ["24"], "codecs": ["ProRes:HQ"]]
}

@Test func optionsFromTheCamera() throws {
  let option = try #require(FormatOption(offSpeedRow))
  #expect(option.name == "4K 2.4:1")
  #expect(option.record.description == "4096 × 1720")
  #expect(option.offSpeed == 5...75)

  let plain = try #require(FormatOption(plainRow))
  #expect(plain.sensor == nil)
  #expect(plain.offSpeed == nil)
  #expect(FormatOption(plainRow.merging(["minOffSpeedFrameRate": 0]) { $1 })?.offSpeed == nil)

  for key in ["recordResolution", "frameRates", "codecs"] {
    #expect(FormatOption(plainRow.filter { $0.key != key }) == nil, "\(key)")
  }
}

@Test func keepsSupportedSettings() throws {
  let option = try #require(FormatOption(offSpeedRow))
  let selection = FormatSelection(
    index: 0, codec: "ProRes:HQ", rate: "60", offSpeed: true, sensorRate: 120
  ).conformed(to: option)
  #expect(
    selection
      == FormatSelection(index: 0, codec: "BRaw:8_1", rate: "60", offSpeed: true, sensorRate: 75))
  let body = selection.body(for: option)
  #expect((body["recordResolution"] as? NSDictionary)?.isEqual(cinema) == true)
  #expect((body["sensorResolution"] as? NSDictionary)?.isEqual(cinema) == true)
}

@Test func formatWithoutOffSpeed() throws {
  let option = try #require(FormatOption(plainRow))
  let selection = FormatSelection(
    index: 0, codec: "ProRes:HQ", rate: "24", offSpeed: true, sensorRate: 60
  ).conformed(to: option)
  #expect(!selection.offSpeed)
  #expect(selection.sensorRate == 0)
  #expect(selection.body(for: option)["sensorResolution"] == nil)
}

@Test func raisesAnUnsetSensorRate() throws {
  let option = try #require(FormatOption(offSpeedRow))
  let selection = FormatSelection(
    index: 0, codec: "BRaw:Q0", rate: "60", offSpeed: false, sensorRate: 0)
  #expect(selection.conformed(to: option).sensorRate == 5)
}

@Test func findsTheCurrentFormat() throws {
  let options = [offSpeedRow, plainRow].compactMap(FormatOption.init)
  let format: JSON = ["recordResolution": hd, "codec": "ProRes:HQ", "frameRate": "24"]
  #expect(FormatSelection(format, in: options)?.index == 1)
  #expect(FormatSelection(format.merging(["codec": "BRaw:Q0"]) { $1 }, in: options) == nil)
  #expect(FormatSelection([:], in: options) == nil)
}
