import CameraCore
import PanelKit
import SwiftUI

/// What the selected input of an audio channel supports.
struct AudioInput {
  let capabilities: JSON
  /// Nil for inputs with a fixed gain.
  let range: ClosedRange<Double>?

  init(_ description: JSON) {
    // Documented as an object, but the Pocket 4K sends an array of objects.
    let list = description["capabilities"] as? [JSON] ?? [description.object("capabilities")]
    capabilities = list.reduce(into: JSON()) { $0.merge($1) { $1 } }
    let limits = description.object("gainRange")
    if let low = limits.num("Min"), let high = limits.num("Max"), low < high {
      range = low...high
    } else {
      range = nil
    }
  }
}

struct AudioPage: View {
  let camera: Camera

  var body: some View {
    let count = camera.audioChannels
    ScrollView(.horizontal, showsIndicators: count > 2) {
      HStack(alignment: .top, spacing: 0) {
        ForEach(0..<count, id: \.self) { index in
          ChannelStrip(camera: camera, index: index)
            .frame(width: count == 1 ? 336 : 168, height: 480)
            .overlay(alignment: .leading) {
              if index > 0 { Rectangle().fill(.white.opacity(0.15)).frame(width: 1) }
            }
        }
      }
    }
    .frame(height: 484)
  }
}

private struct ChannelStrip: View {
  let camera: Camera
  let index: Int
  @State private var confirmsPhantomPower = false

  private func path(_ property: String) -> String { Endpoint.audioChannel(index, property) }

  private var inputs: [String] {
    if let list = camera.data[path("supportedInputs")] as? [JSON] {
      return list.filter { $0.yes("available") }.compactMap { $0.text("input") }
    }
    return camera.data[Endpoint.audioInputs] as? [String] ?? []
  }

  var body: some View {
    VStack(spacing: 16) {
      Text(String(format: "CH %02d", index + 1)).tracking(2)
        .font(.system(size: 12, weight: .bold))
      if let input = camera.obj(path("input")).text("input") {
        Menu(input) {
          ForEach(inputs, id: \.self) { name in
            Button(name) { camera.put(path("input"), ["input": name]) }
          }
        }
        .disabled(inputs.isEmpty)
      }
      Rule()
      if camera.obj(path("available"))["available"] as? Bool != false {
        let input = AudioInput(camera.obj(path("input/description")).object("description"))
        level(input.range)
        features(input.capabilities)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 14)
    .alert("Enable 48V on CH \(index + 1)?", isPresented: $confirmsPhantomPower) {
      Button("Enable", role: .destructive) { enable("phantomPower", true) }
      Button("Cancel", role: .cancel) {}
    }
  }

  @ViewBuilder private func level(_ range: ClosedRange<Double>?) -> some View {
    let level = camera.obj(path("level"))
    if let gain = level.num("gain") {
      Text("GAIN · dB").foregroundStyle(.secondary)
      if let range {
        let value = camera.binding(path("level"), "gain", default: gain)
        EditableDisplay(title: "Gain", value: gain, range: range) { value.wrappedValue = $0 }
        Fader(value: value, range: range).frame(width: 102, height: 210)
      } else {
        Digits(number(gain), height: 26)
      }
    } else if let normalised = level.normalised {
      Text("LEVEL · %").foregroundStyle(.secondary)
      Digits(number(normalised * 100), height: 22)
    }
  }

  private func features(_ capabilities: JSON) -> some View {
    HStack(spacing: 6) {
      if capabilities.yes("LowCutFilter") { feature("lowCutFilter", "HPF") }
      let padding = capabilities.object("Padding")
      if padding.yes("available") {
        feature("padding", "PAD").disabled(padding.yes("forced"))
      }
      if capabilities.yes("PhantomPower") { feature("phantomPower", "48V", color: .red) }
    }
  }

  @ViewBuilder private func feature(_ endpoint: String, _ label: String, color: Color = .orange)
    -> some View
  {
    if let on = camera.obj(path(endpoint))["enabled"] as? Bool {
      Key(title: label, lit: on, color: color, width: 44) {
        // Phantom power can damage some microphones.
        if endpoint == "phantomPower" && !on {
          confirmsPhantomPower = true
        } else {
          enable(endpoint, !on)
        }
      }
    }
  }

  private func enable(_ endpoint: String, _ enabled: Bool) {
    camera.put(path(endpoint), ["enabled": enabled])
  }
}
