import CameraCore
import PanelKit
import SwiftUI

func codecLabel(_ raw: String) -> String {
  switch raw {
  case "ProResRaw:ProResRaw": return "ProRes RAW"
  case "ProResRaw:ProResRaw_HQ": return "ProRes RAW HQ"
  case "ProRes:Original": return "ProRes 422"
  default:
    return raw.replacingOccurrences(of: "BRaw", with: "BRAW").replacingOccurrences(
      of: ":", with: " "
    ).replacingOccurrences(of: "_", with: ":")
  }
}

struct FormatOption {
  let record: [String: Int]
  let sensor: [String: Int]?
  let label: String
  let codecs: [String]
  let rates: [String]
  let bounds: ClosedRange<Int>?
  init?(_ row: JSON) {
    guard let size = row["recordResolution"] as? [String: Int],
      let w = size["width"], let h = size["height"],
      let codes = row["codecs"] as? [String], !codes.isEmpty,
      let fps = row["frameRates"] as? [String], !fps.isEmpty
    else { return nil }
    record = size
    sensor = row["sensorResolution"] as? [String: Int]
    codecs = codes
    rates = fps
    let descriptor = row["resolutionDescriptor"] as? JSON
    label = [descriptor?["description"] as? String, "\(w) × \(h)"].compactMap { $0 }.joined(
      separator: "  ·  ")
    if let lo = row["minOffSpeedFrameRate"] as? Int, let hi = row["maxOffSpeedFrameRate"] as? Int,
      lo > 0, hi >= lo
    {
      bounds = lo...hi
    } else {
      bounds = nil
    }
  }
  var area: String? {
    guard let w = sensor?["width"], let h = sensor?["height"] else { return nil }
    return "\(w) × \(h)"
  }
}

struct FormatSelection: Hashable {
  var index: Int
  var codec: String
  var rate: String
  var off: Bool
  var fps: Int
  mutating func select(_ index: Int, option: FormatOption) {
    self.index = index
    if !option.codecs.contains(codec) { codec = option.codecs[0] }
    if !option.rates.contains(rate) { rate = option.rates[0] }
    if let range = option.bounds {
      fps = min(range.upperBound, max(range.lowerBound, fps))
    } else {
      off = false
    }
  }
  func payload(for option: FormatOption) -> JSON {
    var body: JSON = [
      "recordResolution": option.record, "codec": codec, "frameRate": rate, "offSpeedEnabled": off,
      "offSpeedFrameRate": fps,
    ]
    if let sensor = option.sensor { body["sensorResolution"] = sensor }
    return body
  }
}

extension Camera {
  var formats: [FormatOption] {
    (obj("/system/supportedFormats")["supportedFormats"] as? [JSON] ?? []).compactMap(
      FormatOption.init)
  }
  var formatSelection: FormatSelection? {
    let f = obj("/system/format")
    guard recording != nil, let codec = f["codec"] as? String, let rate = f["frameRate"] as? String,
      let i = formats.firstIndex(where: {
        $0.record == f["recordResolution"] as? [String: Int]
          && $0.sensor == f["sensorResolution"] as? [String: Int] && $0.codecs.contains(codec)
          && $0.rates.contains(rate)
      })
    else { return nil }
    return FormatSelection(
      index: i, codec: codec, rate: rate, off: f.yes("offSpeedEnabled"),
      fps: f["offSpeedFrameRate"] as? Int ?? 0)
  }
}

struct FormatPage: View {
  let camera: Camera
  let active: FormatSelection
  private func change(_ edit: (inout FormatSelection) -> Void) {
    guard camera.formatSelection == active else { return }
    var next = active
    edit(&next)
    guard next != active else { return }
    camera.applyFormat(next.payload(for: camera.formats[next.index]))
  }

  var body: some View {
    let formats = camera.formats
    if formats.indices.contains(active.index) {
      let option = formats[active.index]
      ScrollView {
        VStack(spacing: 14) {
          HStack {
            Text("RESOLUTION")
            Spacer()
            Menu(option.label) {
              ForEach(formats.indices, id: \.self) { i in
                let f = formats[i]
                let suffix = f.sensor != f.record ? f.area.map { "  /  " + $0 } ?? "" : ""
                Button {
                  change { $0.select(i, option: f) }
                } label: {
                  if i == active.index {
                    Label(f.label + suffix, systemImage: "checkmark")
                  } else {
                    Text(f.label + suffix)
                  }
                }
              }
            }.frame(width: 215)
          }
          Rule()
          Text("CODEC").tracking(0.8)
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8
          ) {
            ForEach(option.codecs, id: \.self) { codec in
              Key(title: codecLabel(codec), lit: codec == active.codec, width: 101) {
                change { $0.codec = codec }
              }
            }
          }
          Rule()
          Text("PROJECT FPS").tracking(0.8)
          LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8
          ) {
            ForEach(option.rates, id: \.self) { rate in
              Key(title: rate, lit: rate == active.rate, width: 74) { change { $0.rate = rate } }
            }
          }
          if let range = option.bounds {
            Rule()
            HStack {
              VStack(spacing: 9) {
                Text("OFF SPEED")
                HStack {
                  Key(title: "OFF", lit: !active.off) { change { $0.off = false } }
                  Key(title: "ON", lit: active.off) { change { $0.off = true } }
                }
              }.frame(width: 142)
              StepDisplay(
                name: "SENSOR FPS", value: Double(active.fps), options: range.map(Double.init)
              ) { fps in
                change { $0.fps = Int(fps) }
              }.disabled(!active.off)
            }
          }
        }
        .disabled(camera.formatPending || camera.recording != false || camera.recordingPending)
        .padding(.horizontal, 4).padding(.vertical, 16)
      }
    }
  }
}
