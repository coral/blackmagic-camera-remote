import CameraCore
import PanelKit
import SwiftUI

// The wheel changes chroma in the constant-RGB-average plane. The camera
// keeps an independent fourth component (luma) for each correction.
struct Chroma {
  static let keys = ["red", "green", "blue"]
  static let start = -105.0 * Double.pi / 180
  let range: ClosedRange<Double>
  let rgb: [Double]

  private var mean: Double { rgb.reduce(0, +) / 3 }
  private func direction(_ angle: Double) -> [Double] {
    [0.0, 1, 2].map { cos(angle - Self.start + $0 * 2 * .pi / 3) }
  }

  // Scale each ray to its first channel limit. A quadratic response
  // leaves extra travel around neutral for small corrections.
  private func extent(_ ray: [Double]) -> Double {
    ray.map { $0 > 0 ? (range.upperBound - mean) / $0 : (mean - range.lowerBound) / -$0 }.min() ?? 0
  }

  func values(at point: CGPoint) -> [Double] {
    let ray = direction(atan2(point.y, point.x))
    let scale = max(0, extent(ray)) * min(1, point.x * point.x + point.y * point.y)
    return ray.map { min(range.upperBound, max(range.lowerBound, mean + $0 * scale)) }
  }

  var point: CGPoint {
    let x = rgb[0] - mean
    let y = (rgb[2] - rgb[1]) / sqrt(3.0)
    let angle = atan2(y, x) + Self.start
    let limit = extent(direction(angle))
    guard limit > 0 else { return .zero }
    let radius = sqrt(min(1, hypot(x, y) / limit))
    return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
  }
}

private struct Correction: Identifiable {
  let id: String
  let label: String
  let key: String
  let range: ClosedRange<Double>
  let neutral: Double

  init(
    _ id: String, _ label: String, _ range: ClosedRange<Double>, _ neutral: Double,
    key: String = "luma"
  ) {
    self.id = "/colorCorrection/" + id
    self.label = label
    self.key = key
    self.range = range
    self.neutral = neutral
  }
}

struct ColorPage: View {
  let camera: Camera
  private static let wheels = [
    Correction("lift", "LIFT", -2...2, 0), Correction("gamma", "GAMMA", -4...4, 0),
    Correction("gain", "GAIN", 0...16, 1), Correction("offset", "OFFSET", -8...8, 0),
  ]
  private static let trims = [
    Correction("contrast", "CONT", 0...2, 1, key: "adjust"),
    Correction("contrast", "PIVOT", 0...1, 0.5, key: "pivot"),
    Correction("color", "SAT", 0...2, 1, key: "saturation"),
    Correction("color", "HUE", -1...1, 0, key: "hue"),
    Correction("lumaContribution", "LUMA", 0...1, 1, key: "lumaContribution"),
  ]

  private func value(_ c: Correction, _ key: String) -> Double? {
    (camera.data[c.id] as? [String: Any])?[key] as? Double
  }

  private func binding(_ c: Correction, _ key: String) -> Binding<Double> {
    Binding(
      get: { value(c, key) ?? c.neutral },
      set: { camera.put(c.id, [key: $0]) })
  }

  private var wheels: [Correction] {
    Self.wheels.filter { c in Chroma.keys.allSatisfy { value(c, $0) != nil } }
  }

  private var trims: [Correction] { Self.trims.filter { value($0, $0.key) != nil } }

  private func reset(_ c: Correction) {
    var fields = Dictionary(uniqueKeysWithValues: Chroma.keys.map { ($0, c.neutral) })
    if value(c, c.key) != nil { fields[c.key] = c.neutral }
    camera.put(c.id, fields)
  }

  var body: some View {
    VStack(spacing: 8) {
      LazyVGrid(columns: [GridItem(.fixed(156), spacing: 16), GridItem(.fixed(156))], spacing: 10) {
        ForEach(wheels) { c in
          VStack(spacing: 4) {
            Text(c.label).tracking(0.8)
              .frame(maxWidth: .infinity, minHeight: 16)
              .overlay(alignment: .trailing) {
                Button {
                  reset(c)
                } label: {
                  Image(systemName: "arrow.counterclockwise").frame(width: 24, height: 18)
                }.buttonStyle(.plain).accessibilityLabel("Reset " + c.label)
              }
            ColorDisc(
              chroma: Chroma(range: c.range, rgb: Chroma.keys.map { value(c, $0) ?? c.neutral })
            ) {
              camera.put(c.id, Dictionary(uniqueKeysWithValues: zip(Chroma.keys, $0)))
            }
            .frame(width: 112, height: 112)
            .accessibilityHidden(true)
            HStack(spacing: 3) {
              ForEach(Chroma.keys.indices, id: \.self) { i in
                NumberSlot(
                  value: binding(c, Chroma.keys[i]), range: c.range,
                  title: c.label + " " + Chroma.keys[i]
                )
                .overlay(alignment: .bottom) {
                  [Color.red, .green, .blue][i].frame(height: 1.5)
                }
              }
            }
            if value(c, c.key) != nil {
              HStack(spacing: 3) {
                TrimTrack(value: binding(c, c.key), range: c.range)
                  .controlSize(.mini).tint(.gray)
                  .accessibilityLabel(c.label + " luminance")
                NumberSlot(value: binding(c, c.key), range: c.range, title: c.label + " luminance")
                  .frame(width: 50)
              }
            }
          }.frame(width: 156)
        }
      }
      Divider()
      HStack(spacing: 12) {
        ForEach(trims, id: \.key) { c in
          VStack(spacing: 4) {
            Knob(value: binding(c, c.key), range: c.range, step: 0.01, size: 40, neutral: c.neutral)
              .accessibilityLabel(c.label)
            Text(c.label).tracking(0.6).frame(height: 13)
            NumberSlot(value: binding(c, c.key), range: c.range, title: c.label)
          }.frame(width: 56)
        }
      }
      Button {
        wheels.forEach { reset($0) }
        for (path, controls) in Dictionary(grouping: trims, by: \.id) {
          camera.put(path, Dictionary(uniqueKeysWithValues: controls.map { ($0.key, $0.neutral) }))
        }
      } label: {
        Text("RESET ALL").frame(width: 84, height: 20)
      }
      .buttonStyle(KeyStyle())
    }
    .font(.system(size: 10, weight: .semibold))
    .frame(maxWidth: .infinity)
  }
}

private struct NumberSlot: View {
  @Binding var value: Double
  let range: ClosedRange<Double>
  let title: String
  @State private var draft: String?
  @FocusState private var editing: Bool

  private func commit() {
    if let draft, let number = Double(draft), number.isFinite {
      value = min(range.upperBound, max(range.lowerBound, number))
    }
    draft = nil
  }

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.64))
      if draft != nil {
        TextField(title, text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
          .textFieldStyle(.plain).multilineTextAlignment(.center).labelsHidden()
          .focused($editing).onAppear { editing = true }
      } else {
        Button {
          draft = String(format: "%.3f", value)
        } label: {
          Text(String(format: "%.3f", value)).frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(
          String(format: "%.3f", value))
      }
    }.font(.system(size: 10, weight: .medium, design: .monospaced))
      .frame(maxWidth: .infinity).frame(height: 18)
      .onSubmit {
        commit()
        editing = false
      }
      .onChange(of: editing) { _, active in if !active { commit() } }
      .onExitCommand {
        draft = nil
        editing = false
      }
  }
}

private struct ColorDisc: View {
  let chroma: Chroma
  let update: ([Double]) -> Void
  @State private var origin: Chroma?
  @State private var dragPoint: CGPoint?
  private let radius = 50.0

  var body: some View {
    let point = dragPoint ?? chroma.point
    let spectrum = AngularGradient(
      colors: [.red, Color(nsColor: .magenta), .blue, .cyan, .green, .yellow, .red],
      center: .center, angle: .radians(Chroma.start))
    ZStack {
      Circle().fill(.black).shadow(color: .white.opacity(0.2), radius: 0.5, y: 1)
      Circle().fill(spectrum).padding(4)
      Circle().fill(.black.opacity(0.52)).padding(7)
      Circle().fill(
        RadialGradient(
          colors: [Color(white: 0.21), .black.opacity(0.42)],
          center: .center, startRadius: 1, endRadius: radius)
      ).padding(7)
      Group {
        Rectangle().frame(width: 98, height: 0.5)
        Rectangle().frame(width: 0.5, height: 98)
      }.foregroundStyle(.white.opacity(0.3))
      Circle().fill(.white).frame(width: 5, height: 5).shadow(color: .black, radius: 1)
        .offset(x: point.x * radius, y: point.y * radius)
    }
    .contentShape(Circle())
    .gesture(
      DragGesture(minimumDistance: 0).onChanged { drag in
        let base = origin ?? chroma
        if origin == nil { origin = base }
        let p: CGPoint
        if NSEvent.modifierFlags.contains(.shift) {
          p = CGPoint(
            x: base.point.x + drag.translation.width / (radius * 10),
            y: base.point.y + drag.translation.height / (radius * 10))
        } else {
          p = CGPoint(x: (drag.location.x - 56) / radius, y: (drag.location.y - 56) / radius)
        }
        let values = base.values(at: p)
        dragPoint = Chroma(range: base.range, rgb: values).point
        update(values)
      }.onEnded { _ in
        origin = nil
        dragPoint = nil
      })
  }
}

struct TrimTrack: View {
  @Binding var value: Double
  let range: ClosedRange<Double>
  @State private var start: Double?
  var body: some View {
    GeometryReader { geo in
      let length = max(1, geo.size.width - 10)
      let span = range.upperBound - range.lowerBound
      ZStack(alignment: .leading) {
        Capsule().fill(.black).frame(height: 9)
        HStack(spacing: 0) {
          ForEach(0..<24, id: \.self) { _ in
            Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 6)
            Spacer(minLength: 0)
          }
        }.padding(.horizontal, 5)
        RoundedRectangle(cornerRadius: 2).fill(
          .linearGradient(
            colors: [.gray, .white, .gray], startPoint: .leading, endPoint: .trailing)
        )
        .frame(width: 10, height: 14).offset(x: length * (value - range.lowerBound) / span)
      }.frame(height: 18).contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { g in
            if start == nil { start = value }
            let fine = NSEvent.modifierFlags.contains(.shift)
            let next =
              fine
              ? (start ?? value) + g.translation.width * span / length / 10
              : range.lowerBound + (g.location.x - 5) * span / length
            value = max(range.lowerBound, min(range.upperBound, (next * 1000).rounded() / 1000))
          }.onEnded { _ in start = nil })
    }.frame(height: 18).accessibilityElement().accessibilityValue(number(value))
      .accessibilityAdjustableAction { dir in
        value = min(
          range.upperBound, max(range.lowerBound, value + (dir == .increment ? 0.01 : -0.01)))
      }
  }
}
