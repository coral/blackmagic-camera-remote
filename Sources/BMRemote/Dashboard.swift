import CameraCore
import PanelKit
import SwiftUI

extension Dictionary where Key == String, Value == Any {
  func num(_ key: String) -> Double? { (self[key] as? NSNumber)?.doubleValue }
  func values(_ key: String) -> [Double] { (self[key] as? [NSNumber] ?? []).map(\.doubleValue) }
  func yes(_ key: String) -> Bool { self[key] as? Bool == true }
}
func number(_ d: Double) -> String {
  d.formatted(
    .number.grouping(.never).precision(.fractionLength(0...2)).locale(
      Locale(identifier: "en_US_POSIX")))
}

struct Key: View {
  let title: String
  var lit = false
  var color = Color.orange
  var width: CGFloat = 54
  let action: () -> Void
  var body: some View {
    Button(action: action) { Text(title).frame(width: width, height: 24) }.buttonStyle(
      KeyStyle(lit: lit, color: color))
  }
}
struct StepDisplay: View {
  @State private var showing = false
  let name: String
  let value: Double
  let options: [Double]
  var scale = 1.0
  let set: (Double) -> Void
  var body: some View {
    VStack(spacing: 5) {
      Text(name).tracking(0.7)
      HStack(spacing: 2) {
        arrow(-1)
        Button {
          showing = true
        } label: {
          Digits(number(value / scale), height: 20).frame(width: 99, height: 34).background(
            .black.opacity(0.52), in: RoundedRectangle(cornerRadius: 4))
        }.buttonStyle(.plain).popover(isPresented: $showing) {
          ScrollView {
            VStack(spacing: 2) {
              ForEach(options, id: \.self) { v in
                Button {
                  showing = false
                  set(v)
                } label: {
                  Text(number(v / scale)).monospacedDigit().frame(width: 95, height: 22)
                    .background(value == v ? Color.orange.opacity(0.35) : .clear)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
            }.padding(4)
          }.frame(width: 116, height: min(240, CGFloat(options.count * 24 + 8)))
        }
        arrow(1)
      }
    }.frame(maxWidth: .infinity)
  }
  func arrow(_ sign: Double) -> some View {
    let next = options.filter { ($0 - value) * sign > 0 }.min { abs($0 - value) < abs($1 - value) }
    return Button {
      if let next { set(next) }
    } label: {
      Image(systemName: sign > 0 ? "chevron.up" : "chevron.down").frame(width: 24, height: 29)
    }.buttonStyle(KeyStyle()).disabled(next == nil)
  }
}

struct Dashboard: View {
  let camera: Camera
  let ui: Presentation
  var shutter: JSON { camera.obj("/video/shutter") }
  var angles: [Double] { camera.obj("/video/supportedShutters").values("shutterAngles") }
  var speeds: [Double] { camera.obj("/video/supportedShutters").values("shutterSpeeds") }
  func lens(_ key: String) -> Bool {
    camera.obj("/lens/" + key + "/description").yes("controllable")
  }
  var lenses: [String] { ["iris", "focus", "zoom"].filter { lens($0) } }
  var body: some View {
    ViewThatFits(in: .vertical) {
      content
      ScrollView { content.padding(.vertical, 6) }
    }
  }
  var content: some View {
    VStack(spacing: 11) {
      if camera.data["/presets"] != nil {
        HStack {
          Text("SCENE FILE").tracking(1).foregroundStyle(.secondary)
          Spacer()
          Text(camera.active?.scene ?? "—").font(.system(.body, design: .monospaced)).lineLimit(1)
        }
        HStack(spacing: 8) {
          ForEach(Array(camera.presets.prefix(5).enumerated()), id: \.element) { index, name in
            Key(title: "\(index+1)", lit: camera.active == name, color: .green, width: 34) {
              recall(name)
            }.help(name.scene)
          }
          Menu {
            ForEach(camera.presets, id: \.self) { name in Button(name.scene) { recall(name) } }
          } label: {
            Image(systemName: "ellipsis").frame(width: 25, height: 23)
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          Spacer(minLength: 0)
          Key(title: "STORE") {
            ui.page = .setup
            ui.store = true
          }
        }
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
            if let angle = shutter.num("shutterAngle"), !angles.isEmpty {
              StepDisplay(
                name: "SHUTTER · °", value: angle, options: angles,
                scale: angles.max()! > 360 ? 100 : 1
              ) {
                camera.put("/video/shutter", ["shutterAngle": $0])
              }.disabled(shutter.yes("continuousShutterAutoExposure"))
            } else if let speed = shutter.num("shutterSpeed"), !speeds.isEmpty {
              StepDisplay(name: "SHUTTER · 1/s", value: speed, options: speeds) {
                camera.put("/video/shutter", ["shutterSpeed": $0])
              }.disabled(shutter.yes("continuousShutterAutoExposure"))
            }
            measurement
          }
          VStack(spacing: 9) {
            exposure
            if let nd = camera.obj("/video/ndFilter").num("stop"),
              camera.obj("/video/ndFilterSelectable").yes("selectable")
            {
              StepDisplay(
                name: "ND", value: nd,
                options: camera.obj("/video/supportedNDFilters").values("supportedStops")
              ) { camera.put("/video/ndFilter", ["stop": $0]) }
            }
          }
        }
      }
      Spacer(minLength: 0)
      if camera.data["/video/whiteBalance"] != nil {
        Rule()
        HStack {
          white("whiteBalance", "WB · K", 50)
          Key(title: "AWB", width: 42) { camera.action("/video/whiteBalance/doAuto") }
          white("whiteBalanceTint", "TINT", 1)
        }
      }
      if !lenses.isEmpty {
        Rule()
        HStack {
          ForEach(lenses, id: \.self) { key in
            let path = "/lens/" + key
            let obj = camera.obj(path)
            if let n = obj.num("normalised") ?? obj.num("normalized") {
              VStack {
                Text(key.uppercased())
                if key == "iris" {
                  HStack {
                    if let f = obj.num("apertureStop") {
                      Digits("F" + number(f), height: 14).fixedSize()
                    }
                    IrisLever(value: binding(path, n))
                  }.disabled(obj.yes("continuousApertureAutoExposure"))
                } else {
                  Knob(value: binding(path, n), range: 0...1, step: 0.001, size: 40)
                  if key == "focus" { Key(title: "AF") { camera.action(path + "/doAutoFocus") } }
                }
              }.frame(maxWidth: .infinity)
            }
          }
        }
      }
      Spacer(minLength: 0)
      Rule()
      if camera.formatSelection != nil {
        Button {
          ui.page = .format
        } label: {
          format.contentShape(Rectangle())
        }.buttonStyle(.plain)
      } else {
        format
      }
    }.padding(.horizontal, 4).padding(.vertical, 10)
  }
  func binding(_ path: String, _ n: Double) -> Binding<Double> {
    Binding(get: { n }, set: { camera.put(path, ["normalised": $0]) })
  }
  func recall(_ name: String) { camera.put("/presets/active", ["preset": name]) }
  @ViewBuilder func stepped(_ title: String, _ key: String, _ list: String) -> some View {
    let options = camera.obj("/video/" + list).values(list)
    if let n = camera.obj("/video/" + key).num(key), !options.isEmpty {
      StepDisplay(name: title, value: n, options: options) {
        camera.put("/video/" + key, [key: $0])
      }
    }
  }
  var measurement: some View {
    VStack(spacing: 8) {
      if let mode = camera.obj("/video/shutter/measurement")["measurement"] as? String {
        HStack {
          ForEach(["Angle", "Speed"], id: \.self) { m in
            Key(title: m.uppercased(), lit: mode == "Shutter" + m, width: 68) {
              camera.put("/video/shutter/measurement", ["measurement": "Shutter" + m])
            }.disabled(m == "Angle" ? angles.isEmpty : speeds.isEmpty)
          }
        }
      }
    }
  }
  @ViewBuilder var exposure: some View {
    let state = camera.obj("/video/autoExposure")
    if let mode = state["mode"] as? String {
      let type = state["type"] as? String ?? ""
      let types = lens("iris") ? ["Shutter", "Iris", "Iris,Shutter", "Shutter,Iris"] : ["Shutter"]
      VStack(spacing: 7) {
        Text("AUTO EXPOSURE").tracking(0.7)
        if types.count > 1 {
          Menu(type.isEmpty ? "Shutter" : type.replacingOccurrences(of: ",", with: " → ")) {
            ForEach(types, id: \.self) { option in
              Button(option.replacingOccurrences(of: ",", with: " → ")) {
                camera.put("/video/autoExposure", ["mode": "Continuous", "type": option])
              }
            }
          }.frame(width: 145, height: 32).controlSize(.small).disabled(mode != "Continuous")
        } else {
          Text("SHUTTER").foregroundStyle(.secondary).frame(width: 145, height: 32).background(
            .black.opacity(0.38), in: RoundedRectangle(cornerRadius: 4))
        }
        HStack(spacing: 6) {
          ForEach(["Off", "OneShot", "Continuous"], id: \.self) { m in
            Key(
              title: m == "Continuous" ? "AUTO" : m == "Off" ? "OFF" : "ONCE", lit: mode == m,
              width: 45
            ) {
              camera.put(
                "/video/autoExposure",
                ["mode": m, "type": m == "Off" ? "" : types.contains(type) ? type : "Shutter"])
            }.help(
              m == "Continuous"
                ? "Continuous auto exposure" : m == "Off" ? "Manual exposure" : "Set exposure once")
          }
        }
      }.frame(maxWidth: .infinity)
    }
  }
  @ViewBuilder func white(_ key: String, _ title: String, _ step: Double) -> some View {
    let path = "/video/" + key
    if let n = camera.obj(path).num(key),
      let limits = camera.obj(path + "/description")[key] as? JSON,
      let low = limits.num("min"), let high = limits.num("max"), low < high
    {
      VStack(spacing: 6) {
        Text(title).tracking(1)
        EditableDisplay(value: n, range: low...high) { camera.put(path, [key: $0]) }
        Knob(
          value: Binding(get: { n }, set: { camera.put(path, [key: $0]) }), range: low...high,
          step: step, size: lenses.isEmpty ? 60 : 42, neutral: key.hasSuffix("Tint") ? 0 : nil)
      }.frame(maxWidth: .infinity)
    }
  }
  var format: some View {
    let f = camera.obj("/system/format")
    let slots = camera.obj("/media/workingset")["workingset"] as? [Any] ?? []
    let active = slots.compactMap { $0 as? JSON }.first { $0.yes("activeDisk") }
    return HStack {
      if let codec = f["codec"] as? String {
        Text(codecLabel(codec))
      }
      if let res = f["recordResolution"] as? JSON, let h = res.num("height") {
        Text(number(h) + "p")
      }
      if let fps = f["frameRate"] as? String { Text(fps) }
      if f.yes("offSpeedEnabled"), let sensor = f.num("offSpeedFrameRate") {
        Text(number(sensor) + " fps").foregroundStyle(.orange)
      }
      Spacer()
      if let time = active?["remainingRecordTime"] as? Int {
        Text("\(time/60)m \(time%60)s").foregroundStyle(.orange)
      }
    }.font(.system(size: 12, weight: .medium, design: .monospaced)).lineLimit(1)
  }
}
struct EditableDisplay: View {
  let value: Double
  let range: ClosedRange<Double>
  let set: (Double) -> Void
  @State private var editing = false
  @State private var text = ""
  @FocusState private var focus: Bool
  var body: some View {
    Group {
      if editing {
        TextField("", text: $text).focused($focus).onAppear { focus = true }
          .onSubmit {
            if let v = Double(text), range.contains(v) { set(v) }
            editing = false
          }
          .onChange(of: focus) { if !focus { editing = false } }
      } else {
        Button {
          text = number(value)
          editing = true
        } label: {
          Digits(number(value), height: 19)
        }.buttonStyle(.plain)
      }
    }.frame(width: 90, height: 30)
  }
}
