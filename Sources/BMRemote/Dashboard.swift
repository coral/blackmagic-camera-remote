import CameraCore
import PanelKit
import SwiftUI

struct Dashboard: View {
  let camera: Camera
  let ui: Presentation

  var body: some View {
    ViewThatFits(in: .vertical) {
      content
      ScrollView { content.padding(.vertical, 6) }
    }
  }

  private var content: some View {
    VStack(spacing: 11) {
      if camera.data[Endpoint.presets] != nil {
        scenes
        Rule()
      }
      Spacer(minLength: 0)
      Grid(horizontalSpacing: 10, verticalSpacing: 14) {
        GridRow {
          stepped("ISO", "iso", "supportedISOs")
          stepped("GAIN · dB", "gain", "supportedGains")
        }
        GridRow {
          VStack(spacing: 9) {
            shutter
            shutterUnit
          }
          VStack(spacing: 9) {
            autoExposure
            filter
          }
        }
      }
      Spacer(minLength: 0)
      if camera.data["/video/whiteBalance"] != nil {
        Rule()
        HStack {
          whiteBalance("whiteBalance", "WB · K", step: 50)
          Key(title: "AWB", width: 42) { camera.action("/video/whiteBalance/doAuto") }
          whiteBalance("whiteBalanceTint", "TINT", step: 1, neutral: 0)
        }
      }
      if !lenses.isEmpty {
        Rule()
        HStack {
          ForEach(lenses, id: \.self) { lens($0) }
        }
      }
      Spacer(minLength: 0)
      Rule()
      if camera.formatSelection != nil {
        Button {
          ui.page = .format
        } label: {
          format.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      } else {
        format
      }
    }
    .padding(.horizontal, 4)
    .padding(.vertical, 10)
  }

  // MARK: Scenes

  @ViewBuilder private var scenes: some View {
    HStack {
      Text("SCENE FILE").tracking(1).foregroundStyle(.secondary)
      Spacer()
      Text(camera.activePreset.map(SceneFile.title) ?? "—")
        .font(.system(.body, design: .monospaced)).lineLimit(1)
    }
    HStack(spacing: 8) {
      ForEach(Array(camera.presets.prefix(5).enumerated()), id: \.element) { index, file in
        Key(title: "\(index + 1)", lit: camera.activePreset == file, color: .green, width: 34) {
          camera.recall(file)
        }
        .help(SceneFile.title(file))
      }
      Menu {
        ForEach(camera.presets, id: \.self) { file in
          Button(SceneFile.title(file)) { camera.recall(file) }
        }
      } label: {
        Image(systemName: "ellipsis").frame(width: 25, height: 23)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      Spacer(minLength: 0)
      Key(title: "STORE") {
        ui.page = .setup
        ui.store = true
      }
    }
  }

  // MARK: Exposure

  @ViewBuilder private func stepped(_ title: String, _ key: String, _ list: String) -> some View {
    let options = camera.obj("/video/" + list).nums(list)
    if let value = camera.obj("/video/" + key).num(key), !options.isEmpty {
      StepDisplay(name: title, value: value, options: options) {
        camera.put("/video/" + key, [key: $0])
      }
    }
  }

  private var angles: [Double] { camera.obj("/video/supportedShutters").nums("shutterAngles") }
  private var speeds: [Double] { camera.obj("/video/supportedShutters").nums("shutterSpeeds") }

  @ViewBuilder private var shutter: some View {
    let state = camera.obj("/video/shutter")
    Group {
      if let angle = state.num("shutterAngle"), let widest = angles.max() {
        // Cameras report angles in degrees or in hundredths of a degree.
        StepDisplay(
          name: "SHUTTER · °", value: angle, options: angles, scale: widest > 360 ? 100 : 1
        ) { camera.put("/video/shutter", ["shutterAngle": $0]) }
      } else if let speed = state.num("shutterSpeed"), !speeds.isEmpty {
        StepDisplay(name: "SHUTTER · 1/s", value: speed, options: speeds) {
          camera.put("/video/shutter", ["shutterSpeed": $0])
        }
      }
    }
    .disabled(state.yes("continuousShutterAutoExposure"))
  }

  @ViewBuilder private var shutterUnit: some View {
    let path = "/video/shutter/measurement"
    if let unit = camera.obj(path).text("measurement") {
      HStack {
        Key(title: "ANGLE", lit: unit == "ShutterAngle", width: 68) {
          camera.put(path, ["measurement": "ShutterAngle"])
        }
        .disabled(angles.isEmpty)
        Key(title: "SPEED", lit: unit == "ShutterSpeed", width: 68) {
          camera.put(path, ["measurement": "ShutterSpeed"])
        }
        .disabled(speeds.isEmpty)
      }
    }
  }

  private static let exposureModes = [
    (mode: "Off", title: "OFF", help: "Manual exposure"),
    (mode: "OneShot", title: "ONCE", help: "Set exposure once"),
    (mode: "Continuous", title: "AUTO", help: "Continuous auto exposure"),
  ]

  @ViewBuilder private var autoExposure: some View {
    let path = "/video/autoExposure"
    let state = camera.obj(path)
    if let mode = state.text("mode") {
      let types =
        lenses.contains("iris") ? ["Shutter", "Iris", "Iris,Shutter", "Shutter,Iris"] : ["Shutter"]
      let reported = state.text("type") ?? ""
      let type = types.contains(reported) ? reported : "Shutter"
      VStack(spacing: 7) {
        Text("AUTO EXPOSURE").tracking(0.7)
        if types.count > 1 {
          Menu(exposureLabel(reported.isEmpty ? type : reported)) {
            ForEach(types, id: \.self) { option in
              Button(exposureLabel(option)) {
                camera.put(path, ["mode": "Continuous", "type": option])
              }
            }
          }
          .frame(width: 145, height: 32)
          .controlSize(.small)
          .disabled(mode != "Continuous")
        } else {
          Text("SHUTTER").foregroundStyle(.secondary)
            .frame(width: 145, height: 32)
            .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 4))
        }
        HStack(spacing: 6) {
          ForEach(Self.exposureModes, id: \.mode) { item in
            Key(title: item.title, lit: mode == item.mode, width: 45) {
              camera.put(path, ["mode": item.mode, "type": item.mode == "Off" ? "" : type])
            }
            .help(item.help)
          }
        }
      }
      .frame(maxWidth: .infinity)
    }
  }

  private func exposureLabel(_ type: String) -> String {
    type.replacingOccurrences(of: ",", with: " → ")
  }

  @ViewBuilder private var filter: some View {
    if let stop = camera.obj("/video/ndFilter").num("stop"),
      camera.obj("/video/ndFilterSelectable").yes("selectable")
    {
      StepDisplay(
        name: "ND", value: stop,
        options: camera.obj("/video/supportedNDFilters").nums("supportedStops")
      ) { camera.put("/video/ndFilter", ["stop": $0]) }
    }
  }

  @ViewBuilder private func whiteBalance(
    _ key: String, _ title: String, step: Double, neutral: Double? = nil
  ) -> some View {
    let path = "/video/" + key
    let limits = camera.obj(path + "/description").object(key)
    if let value = camera.obj(path).num(key),
      let low = limits.num("min"), let high = limits.num("max"), low < high
    {
      VStack(spacing: 6) {
        Text(title).tracking(1)
        EditableDisplay(title: title, value: value, range: low...high) {
          camera.put(path, [key: $0.rounded()])
        }
        Knob(
          value: camera.binding(path, key, default: value), range: low...high, step: step,
          size: lenses.isEmpty ? 60 : 42, neutral: neutral)
      }
      .frame(maxWidth: .infinity)
    }
  }

  // MARK: Lens

  private var lenses: [String] {
    ["iris", "focus", "zoom"].filter {
      camera.obj("/lens/\($0)/description").yes("controllable")
    }
  }

  @ViewBuilder private func lens(_ key: String) -> some View {
    let path = "/lens/" + key
    let state = camera.obj(path)
    if let position = state.normalised {
      let value = camera.binding(path, "normalised", default: position)
      VStack {
        Text(key.uppercased())
        if key == "iris" {
          HStack {
            if let stop = state.num("apertureStop") {
              Digits("F" + number(stop), height: 14).fixedSize()
            }
            IrisLever(value: value)
          }
          .disabled(state.yes("continuousApertureAutoExposure"))
        } else {
          Knob(value: value, range: 0...1, step: 0.001, size: 40)
          if key == "focus" { Key(title: "AF") { camera.action(path + "/doAutoFocus") } }
        }
      }
      .frame(maxWidth: .infinity)
    }
  }

  // MARK: Format

  private var format: some View {
    let format = camera.obj(Endpoint.format)
    return HStack {
      if let codec = format.text("codec") { Text(codecLabel(codec)) }
      if let height = format.object("recordResolution").num("height") {
        Text(number(height) + "p")
      }
      if let rate = format.text("frameRate") { Text(rate) }
      if format.yes("offSpeedEnabled"), let rate = format.num("offSpeedFrameRate") {
        Text(number(rate) + " fps").foregroundStyle(.orange)
      }
      Spacer()
      if let time = camera.remainingRecordTime {
        Text("\(time / 60)m \(time % 60)s").foregroundStyle(.orange)
      }
    }
    .font(.system(size: 12, weight: .medium, design: .monospaced))
    .lineLimit(1)
  }
}
