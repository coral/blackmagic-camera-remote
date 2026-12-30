import CameraCore
import PanelKit
import SwiftUI

func codecLabel(_ codec: String) -> String {
  switch codec {
  case "ProResRaw:ProResRaw": "ProRes RAW"
  case "ProResRaw:ProResRaw_HQ": "ProRes RAW HQ"
  case "ProRes:Original": "ProRes 422"
  default:
    codec.replacingOccurrences(of: "BRaw", with: "BRAW")
      .replacingOccurrences(of: ":", with: " ")
      .replacingOccurrences(of: "_", with: ":")
  }
}

extension FormatOption {
  var label: String { [name, "\(record)"].compactMap { $0 }.joined(separator: "  ·  ") }

  /// Includes the sensor area where it differs, to tell apart rows that record
  /// the same resolution.
  var menuLabel: String {
    guard let sensor, sensor != record else { return label }
    return label + "  /  \(sensor)"
  }
}

struct FormatPage: View {
  let camera: Camera
  let active: FormatSelection

  var body: some View {
    let formats = camera.formats
    if formats.indices.contains(active.index) {
      let option = formats[active.index]
      ScrollView {
        VStack(spacing: 14) {
          HStack {
            Text("RESOLUTION")
            Spacer()
            resolutions(formats).frame(width: 215)
          }
          Rule()
          Text("CODEC").tracking(0.8)
          LazyVGrid(columns: columns(3), spacing: 8) {
            ForEach(option.codecs, id: \.self) { codec in
              Key(title: codecLabel(codec), lit: codec == active.codec, width: 101) {
                change { $0.codec = codec }
              }
            }
          }
          Rule()
          Text("PROJECT FPS").tracking(0.8)
          LazyVGrid(columns: columns(4), spacing: 8) {
            ForEach(option.rates, id: \.self) { rate in
              Key(title: rate, lit: rate == active.rate, width: 74) { change { $0.rate = rate } }
            }
          }
          if let rates = option.offSpeed {
            Rule()
            offSpeed(rates)
          }
        }
        .disabled(!camera.canChangeFormat)
        .padding(.horizontal, 4)
        .padding(.vertical, 16)
      }
    }
  }

  private func resolutions(_ formats: [FormatOption]) -> some View {
    Menu(formats[active.index].label) {
      ForEach(formats.indices, id: \.self) { index in
        Button {
          change { $0.index = index }
        } label: {
          if index == active.index {
            Label(formats[index].menuLabel, systemImage: "checkmark")
          } else {
            Text(formats[index].menuLabel)
          }
        }
      }
    }
  }

  private func offSpeed(_ rates: ClosedRange<Int>) -> some View {
    HStack {
      VStack(spacing: 9) {
        Text("OFF SPEED")
        HStack {
          Key(title: "OFF", lit: !active.offSpeed) { change { $0.offSpeed = false } }
          Key(title: "ON", lit: active.offSpeed) { change { $0.offSpeed = true } }
        }
      }
      .frame(width: 142)
      StepDisplay(
        name: "SENSOR FPS", value: Double(active.sensorRate), options: rates.map(Double.init)
      ) { rate in
        change { $0.sensorRate = Int(rate) }
      }
      .disabled(!active.offSpeed)
    }
  }

  private func columns(_ count: Int) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
  }

  private func change(_ edit: (inout FormatSelection) -> Void) {
    // The camera may have changed since this view was drawn.
    guard camera.formatSelection == active else { return }
    var next = active
    edit(&next)
    if next != active { camera.apply(next) }
  }
}
