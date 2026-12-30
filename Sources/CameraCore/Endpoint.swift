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
  public static let gain = "/video/gain"

  /// Properties that follow events, or polling where the camera sends none.
  static let live = [
    product, format, record, timecode, activeMedia, workingSet, audioChannels, audioInputs,
    presets, activePreset, "/camera/power",
    "/lens/iris", "/lens/iris/description", "/lens/focus", "/lens/focus/description",
    "/lens/zoom", "/lens/zoom/description",
    iso, "/video/supportedISOs", gain, "/video/supportedGains",
    "/video/whiteBalance", "/video/whiteBalance/description",
    "/video/whiteBalanceTint", "/video/whiteBalanceTint/description",
    "/video/shutter", "/video/shutter/measurement", "/video/supportedShutters",
    "/video/autoExposure", "/video/ndFilter", "/video/ndFilterSelectable",
    "/video/supportedNDFilters",
    "/colorCorrection/lift", "/colorCorrection/gamma", "/colorCorrection/gain",
    "/colorCorrection/offset", "/colorCorrection/contrast", "/colorCorrection/color",
    "/colorCorrection/lumaContribution",
  ]

  /// Large or rarely changing properties, read only during a full refresh.
  static let occasional = [eventList, supportedFormats]

  static func audio(_ channels: Int) -> [String] {
    (0..<max(channels, 0)).flatMap { channel in
      [
        "available", "input", "input/description", "level", "supportedInputs",
        "lowCutFilter", "padding", "phantomPower",
      ].map { "/audio/channel/\(channel)/" + $0 }
    }
  }

  /// Whether a change to this property can change other properties.
  static func affectsOthers(_ path: String) -> Bool {
    path.hasPrefix(presets) || path.hasSuffix("/input") || path.hasSuffix("/description")
      || [format, audioChannels, "/video/autoExposure", "/video/shutter/measurement"]
        .contains(path)
  }

  /// Whether to show a written value before the camera confirms it, so that
  /// controls follow the gesture.
  static func showsWritesImmediately(_ path: String) -> Bool {
    ["/colorCorrection/", "/lens/", "/video/"].contains { path.hasPrefix($0) }
      || path.hasSuffix("/level")
  }

  /// Color fields are independent: omitted ones keep their value, so queued
  /// writes combine. Elsewhere the latest write replaces the queued one.
  static func mergesWrites(_ path: String) -> Bool { path.hasPrefix("/colorCorrection/") }
}

/// Scene files are the camera's presets, stored as "name.cset".
public enum SceneFile {
  private static let suffix = ".cset"
  private static let forbidden = CharacterSet(charactersIn: "\"/:*?<>|\\")
    .union(.controlCharacters)

  public static func title(_ file: String) -> String {
    file.lowercased().hasSuffix(suffix) ? String(file.dropLast(suffix.count)) : file
  }

  public static func named(_ title: String) -> String { self.title(title) + suffix }

  static func path(_ name: String) throws -> String {
    Endpoint.presets + "/" + (try validated(name))
  }

  static func validated(_ name: String) throws -> String {
    let file = name.lowercased().hasSuffix(suffix) ? name : name + suffix
    guard !title(file).isEmpty, file.rangeOfCharacter(from: forbidden) == nil else {
      throw InvalidSceneName()
    }
    return file
  }
}

struct InvalidSceneName: LocalizedError {
  var errorDescription: String? {
    "A scene name can’t be empty or contain \" / \\ : * ? < > |"
  }
}
