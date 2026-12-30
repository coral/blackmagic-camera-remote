import Foundation

/// Typed views of the properties the camera reported.
extension Camera {
  public func obj(_ path: String) -> JSON { data[path] as? JSON ?? [:] }

  public var name: String? { obj(Endpoint.product).text("deviceName") }
  public var recording: Bool? { obj(Endpoint.record)["recording"] as? Bool }

  public var presets: [String] { obj(Endpoint.presets)["presets"] as? [String] ?? [] }
  public var activePreset: String? { obj(Endpoint.activePreset).text("preset") }

  public var audioChannels: Int {
    min(64, max(0, obj(Endpoint.audioChannels).int("channels") ?? 0))
  }

  public var formats: [FormatOption] {
    (obj(Endpoint.supportedFormats)["supportedFormats"] as? [JSON] ?? [])
      .compactMap(FormatOption.init)
  }

  public var formatSelection: FormatSelection? {
    guard recording != nil else { return nil }
    return FormatSelection(obj(Endpoint.format), in: formats)
  }

  /// Seconds left on the disk being recorded to. Some models mark that disk in
  /// the working set, others only report its index.
  public var remainingRecordTime: Int? {
    let slots = obj(Endpoint.workingSet)["workingset"] as? [Any] ?? []
    if let marked = slots.lazy.compactMap({ $0 as? JSON }).first(where: { $0.yes("activeDisk") }) {
      return marked.int("remainingRecordTime")
    }
    guard let index = obj(Endpoint.activeMedia).int("workingsetIndex"),
      slots.indices.contains(index)
    else { return nil }
    return (slots[index] as? JSON)?.int("remainingRecordTime")
  }

  public func canRecord(_ enabled: Bool) -> Bool {
    connected && !recordingPending && (!formatPending || !enabled)
  }

  public var canChangeFormat: Bool {
    connected && !formatPending && !recordingPending && recording == false
  }
}
