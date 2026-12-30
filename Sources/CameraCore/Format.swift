import Foundation

public struct Resolution: Hashable, Sendable, CustomStringConvertible {
  public let width: Int
  public let height: Int

  init?(_ value: Any?) {
    guard let size = value as? JSON, let width = size.int("width"), let height = size.int("height")
    else { return nil }
    self.width = width
    self.height = height
  }

  var json: JSON { ["width": width, "height": height] }
  public var description: String { "\(width) × \(height)" }
}

/// A resolution the camera can record, and the settings available with it.
public struct FormatOption: Equatable, Sendable {
  public let record: Resolution
  public let sensor: Resolution?
  public let name: String?
  public let codecs: [String]
  public let rates: [String]
  /// Sensor frame rates for off-speed recording, or nil if it isn't available.
  public let offSpeed: ClosedRange<Int>?

  init?(_ row: JSON) {
    guard let record = Resolution(row["recordResolution"]),
      let codecs = row["codecs"] as? [String], !codecs.isEmpty,
      let rates = row["frameRates"] as? [String], !rates.isEmpty
    else { return nil }
    self.record = record
    self.codecs = codecs
    self.rates = rates
    sensor = Resolution(row["sensorResolution"])
    name = row.object("resolutionDescriptor").text("description")
    if let low = row.int("minOffSpeedFrameRate"), let high = row.int("maxOffSpeedFrameRate"),
      low > 0, low <= high
    {
      offSpeed = low...high
    } else {
      offSpeed = nil
    }
  }
}

/// One complete recording format. `index` refers to `Camera.formats`.
public struct FormatSelection: Hashable, Sendable {
  public var index: Int
  public var codec: String
  public var rate: String
  public var offSpeed: Bool
  public var sensorRate: Int

  init(index: Int, codec: String, rate: String, offSpeed: Bool, sensorRate: Int) {
    self.index = index
    self.codec = codec
    self.rate = rate
    self.offSpeed = offSpeed
    self.sensorRate = sensorRate
  }

  init?(_ format: JSON, in options: [FormatOption]) {
    let record = Resolution(format["recordResolution"])
    let sensor = Resolution(format["sensorResolution"])
    guard let codec = format.text("codec"), let rate = format.text("frameRate"),
      let index = options.firstIndex(where: {
        $0.record == record && $0.sensor == sensor && $0.codecs.contains(codec)
          && $0.rates.contains(rate)
      })
    else { return nil }
    self.init(
      index: index, codec: codec, rate: rate, offSpeed: format.yes("offSpeedEnabled"),
      sensorRate: format.int("offSpeedFrameRate") ?? 0)
  }

  /// Keeps the settings the option supports and replaces the others.
  func conformed(to option: FormatOption) -> Self {
    var result = self
    if !option.codecs.contains(codec) { result.codec = option.codecs[0] }
    if !option.rates.contains(rate) { result.rate = option.rates[0] }
    if let range = option.offSpeed {
      result.sensorRate = min(range.upperBound, max(range.lowerBound, sensorRate))
    } else {
      result.offSpeed = false
      result.sensorRate = 0
    }
    return result
  }

  /// The camera validates the combination, so a request has to be complete.
  func body(for option: FormatOption) -> JSON {
    var body: JSON = [
      "recordResolution": option.record.json, "codec": codec, "frameRate": rate,
      "offSpeedEnabled": offSpeed, "offSpeedFrameRate": sensorRate,
    ]
    if let sensor = option.sensor { body["sensorResolution"] = sensor.json }
    return body
  }
}
