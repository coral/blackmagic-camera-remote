import Foundation

public enum Endpoint {
  public static let product = "/system/product"
  public static let format = "/system/format"
  public static let supportedFormats = "/system/supportedFormats"
  public static let eventList = "/event/list"
  public static let record = "/transports/0/record"
  public static let stop = "/transports/0/stop"
  public static let timecode = "/transports/0/timecode"
  public static let activeMedia = "/media/active"
  public static let workingSet = "/media/workingset"
  public static let audioChannels = "/audio/channels"
  public static let audioInputs = "/audio/supportedInputs"
  public static let presets = "/presets"
  public static let activePreset = "/presets/active"
  public static let iso = "/video/iso"
  public static let supportedISOs = "/video/supportedISOs"
  public static let gain = "/video/gain"
  public static let supportedGains = "/video/supportedGains"
  public static let shutter = "/video/shutter"
  public static let shutterUnit = "/video/shutter/measurement"
  public static let supportedShutters = "/video/supportedShutters"
  public static let autoExposure = "/video/autoExposure"
  public static let filter = "/video/ndFilter"
  public static let filterSelectable = "/video/ndFilterSelectable"
  public static let supportedFilters = "/video/supportedNDFilters"
  public static let whiteBalance = "/video/whiteBalance"
  public static let tint = "/video/whiteBalanceTint"

  public static func lens(_ name: String) -> String { "/lens/" + name }

  public static func colorCorrection(_ name: String) -> String { "/colorCorrection/" + name }
  public static func isColorCorrection(_ path: String) -> Bool {
    path.hasPrefix(colorCorrection(""))
  }

  public static func audioChannel(_ index: Int, _ property: String) -> String {
    "/audio/channel/\(index)/" + property
  }

  /// The limits of a property, and whether it can be controlled.
  public static func description(of path: String) -> String { path + "/description" }

  /// Properties that follow events, or polling where the camera sends none.
  static let live =
    [
      product, format, record, timecode, activeMedia, workingSet, audioChannels, audioInputs,
      presets, activePreset, iso, supportedISOs, gain, supportedGains,
      shutter, shutterUnit, supportedShutters, autoExposure,
      filter, filterSelectable, supportedFilters,
    ]
    + [lens("iris"), lens("focus"), lens("zoom"), whiteBalance, tint]
    .flatMap { [$0, description(of: $0)] }
    + ["lift", "gamma", "gain", "offset", "contrast", "color", "lumaContribution"]
    .map(colorCorrection)

  /// Large or rarely changing properties, read only during a full refresh.
  static let occasional = [eventList, supportedFormats]

  static func audio(_ channels: Int) -> [String] {
    (0..<max(channels, 0)).flatMap { index in
      [
        "available", "input", "input/description", "level", "supportedInputs",
        "lowCutFilter", "padding", "phantomPower",
      ].map { audioChannel(index, $0) }
    }
  }

  /// Whether a change to this property can change other properties.
  static func affectsOthers(_ path: String) -> Bool {
    path.hasPrefix(presets) || path.hasSuffix("/input") || path.hasSuffix("/description")
      || [format, audioChannels, autoExposure, shutterUnit].contains(path)
  }

  /// Whether to show a written value before the camera confirms it, so that
  /// controls follow the gesture.
  static func showsWritesImmediately(_ path: String) -> Bool {
    isColorCorrection(path) || path.hasPrefix(lens("")) || path.hasPrefix("/video/")
      || path.hasSuffix("/level")
  }

  /// Color fields are independent: omitted ones keep their value, so queued
  /// writes combine. Elsewhere the latest write replaces the queued one.
  static func mergesWrites(_ path: String) -> Bool { isColorCorrection(path) }
}
