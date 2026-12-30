import CameraCore
import PanelKit
import SwiftUI

struct AudioInput {
  var capabilities: JSON
  var range: ClosedRange<Double>?
  init(_ description: JSON) {
    let caps = description["capabilities"]
    capabilities =
      caps as? JSON ?? (caps as? [JSON] ?? []).reduce(into: JSON()) { $0.merge($1) { _, v in v } }
    if let limits = description["gainRange"] as? JSON, let low = limits.num("Min"),
      let high = limits.num("Max"), low < high
    {
      range = low...high
    }
  }
}

struct AudioPage: View {
  let camera: Camera
  let ui: Presentation
  var body: some View {
    ScrollView(.horizontal, showsIndicators: camera.channels > 2) {
      HStack(alignment: .top, spacing: 0) {
        ForEach(0..<min(camera.channels, 64), id: \.self) { index in
          Channel(camera: camera, path: "/audio/channel/\(index)/", index: index)
            .frame(width: camera.channels == 1 ? 336 : 168, height: 480)
            .overlay(alignment: .leading) {
              if index > 0 { Rectangle().fill(.white.opacity(0.15)).frame(width: 1) }
            }
        }
      }
    }.frame(height: 484)
  }
}

struct Channel: View {
  let camera: Camera
  let path: String
  let index: Int
  @State private var confirm = false
  var info: AudioInput {
    AudioInput(camera.obj(path + "input/description")["description"] as? JSON ?? [:])
  }
  var options: [String] {
    if let list = camera.data[path + "supportedInputs"] as? [JSON] {
      return list.filter { $0.yes("available") }.compactMap { $0["input"] as? String }
    }
    return camera.data["/audio/supportedInputs"] as? [String] ?? []
  }
  var body: some View {
    VStack(spacing: 16) {
      Text("CH 0\(index+1)").tracking(2).font(.system(size: 12, weight: .bold))
      if let input = camera.obj(path + "input")["input"] as? String {
        Menu(input) {
          ForEach(options, id: \.self) { name in
            Button(name) { camera.put(path + "input", ["input": name]) }
          }
        }.disabled(options.isEmpty)
      }
      Rule()
      if camera.obj(path + "available")["available"] as? Bool != false {
        let level = camera.obj(path + "level")
        if let db = level.num("gain") {
          Text("GAIN · dB").foregroundStyle(.secondary)
          if let range = info.range {
            EditableDisplay(value: db, range: range) { set($0) }
            Fader(value: Binding(get: { db }, set: { set($0) }), range: range).frame(
              width: 102, height: 210)
          } else {
            Digits(number(db), height: 26)
          }
        } else if let n = level.num("normalised") ?? level.num("normalized") {
          Text("LEVEL · %").foregroundStyle(.secondary)
          Digits(number(n * 100), height: 22)
        }
        HStack(spacing: 6) {
          if info.capabilities.yes("LowCutFilter") { feature("lowCutFilter", "HPF") }
          if let pad = info.capabilities["Padding"] as? JSON, pad.yes("available") {
            feature("padding", "PAD").disabled(pad.yes("forced"))
          }
          if info.capabilities.yes("PhantomPower") { feature("phantomPower", "48V") }
        }
      }
      Spacer(minLength: 0)
    }.padding(.horizontal, 9).padding(.vertical, 14)
      .alert("Enable 48V on CH \(index+1)?", isPresented: $confirm) {
        Button("Enable", role: .destructive) {
          camera.put(path + "phantomPower", ["enabled": true])
        }
        Button("Cancel", role: .cancel) {}
      }
  }
  func set(_ db: Double) { camera.put(path + "level", ["gain": db]) }
  @ViewBuilder func feature(_ endpoint: String, _ label: String) -> some View {
    if let on = camera.obj(path + endpoint)["enabled"] as? Bool {
      Key(title: label, lit: on, color: endpoint == "phantomPower" ? .red : .orange, width: 44) {
        if endpoint == "phantomPower" && !on {
          confirm = true
        } else {
          camera.put(path + endpoint, ["enabled": !on])
        }
      }
    }
  }
}
