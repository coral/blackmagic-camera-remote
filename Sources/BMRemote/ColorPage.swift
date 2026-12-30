import CameraCore
import PanelKit
import SwiftUI

/// One adjustable value of a color correction property. For a wheel, it's the
/// luma that accompanies the RGB values.
private struct Correction {
  let path: String
  let key: String
  let label: String
  let range: ClosedRange<Double>
  let neutral: Double

  init(
    _ name: String, _ label: String, _ range: ClosedRange<Double>, neutral: Double,
    key: String = "luma"
  ) {
    path = Endpoint.colorCorrection(name)
    self.key = key
    self.label = label
    self.range = range
    self.neutral = neutral
  }

  static let wheels = [
    Correction("lift", "LIFT", -2...2, neutral: 0),
    Correction("gamma", "GAMMA", -4...4, neutral: 0),
    Correction("gain", "GAIN", 0...16, neutral: 1),
    Correction("offset", "OFFSET", -8...8, neutral: 0),
  ]

  static let trims = [
    Correction("contrast", "CONT", 0...2, neutral: 1, key: "adjust"),
    Correction("contrast", "PIVOT", 0...1, neutral: 0.5, key: "pivot"),
    Correction("color", "SAT", 0...2, neutral: 1, key: "saturation"),
    Correction("color", "HUE", -1...1, neutral: 0, key: "hue"),
    Correction("lumaContribution", "LUMA", 0...1, neutral: 1, key: "lumaContribution"),
  ]
}

struct ColorPage: View {
  let camera: Camera

  private var wheels: [Correction] {
    Correction.wheels.filter { wheel in Chroma.keys.allSatisfy { value(wheel, $0) != nil } }
  }

  private var trims: [Correction] { Correction.trims.filter { value($0, $0.key) != nil } }

  var body: some View {
    VStack(spacing: 8) {
      LazyVGrid(columns: [GridItem(.fixed(156), spacing: 16), GridItem(.fixed(156))], spacing: 10) {
        ForEach(wheels, id: \.path) { wheel($0).frame(width: 156) }
      }
      Divider()
      HStack(spacing: 12) {
        ForEach(trims, id: \.key) { trim($0).frame(width: 56) }
      }
      Button {
        wheels.forEach(reset)
        for trim in trims { camera.put(trim.path, [trim.key: trim.neutral]) }
      } label: {
        Text("RESET ALL").frame(width: 84, height: 20)
      }
      .buttonStyle(KeyStyle())
    }
    .font(.system(size: 10, weight: .semibold))
    .frame(maxWidth: .infinity)
  }

  private func wheel(_ item: Correction) -> some View {
    VStack(spacing: 4) {
      Text(item.label).tracking(0.8)
        .frame(maxWidth: .infinity, minHeight: 16)
        .overlay(alignment: .trailing) {
          Button {
            reset(item)
          } label: {
            Image(systemName: "arrow.counterclockwise").frame(width: 24, height: 18)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Reset " + item.label)
        }
      ColorDisc(
        chroma: Chroma(
          range: item.range, rgb: Chroma.keys.map { value(item, $0) ?? item.neutral })
      ) {
        camera.put(item.path, Dictionary(uniqueKeysWithValues: zip(Chroma.keys, $0)))
      }
      .accessibilityHidden(true)
      HStack(spacing: 3) {
        ForEach(Array(zip(Chroma.keys, [Color.red, .green, .blue])), id: \.0) { key, color in
          NumberSlot(
            value: binding(item, key), range: item.range, title: item.label + " " + key
          )
          .overlay(alignment: .bottom) { color.frame(height: 1.5) }
        }
      }
      if value(item, item.key) != nil {
        let luma = binding(item, item.key)
        HStack(spacing: 3) {
          TrimTrack(value: luma, range: item.range)
            .accessibilityLabel(item.label + " luminance")
          NumberSlot(value: luma, range: item.range, title: item.label + " luminance")
            .frame(width: 50)
        }
      }
    }
  }

  private func trim(_ item: Correction) -> some View {
    VStack(spacing: 4) {
      Knob(
        value: binding(item, item.key), range: item.range, step: 0.01, size: 40,
        neutral: item.neutral
      )
      .accessibilityLabel(item.label)
      Text(item.label).tracking(0.6).frame(height: 13)
      NumberSlot(value: binding(item, item.key), range: item.range, title: item.label)
    }
  }

  private func value(_ item: Correction, _ key: String) -> Double? {
    camera.obj(item.path).num(key)
  }

  private func binding(_ item: Correction, _ key: String) -> Binding<Double> {
    camera.binding(item.path, key, default: item.neutral)
  }

  private func reset(_ wheel: Correction) {
    var fields = Dictionary(uniqueKeysWithValues: Chroma.keys.map { ($0, wheel.neutral) })
    if value(wheel, wheel.key) != nil { fields[wheel.key] = wheel.neutral }
    camera.put(wheel.path, fields)
  }
}

private struct ColorDisc: View {
  let chroma: Chroma
  let update: ([Double]) -> Void
  /// The values at the start of the drag, so that rounding doesn't add up.
  @State private var origin: Chroma?
  @State private var dragPoint: CGPoint?
  private let size = 112.0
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
      Circle()
        .fill(
          RadialGradient(
            colors: [Color(white: 0.21), .black.opacity(0.42)],
            center: .center, startRadius: 1, endRadius: radius)
        )
        .padding(7)
      Group {
        Rectangle().frame(width: 98, height: 0.5)
        Rectangle().frame(width: 0.5, height: 98)
      }
      .foregroundStyle(.white.opacity(0.3))
      Circle().fill(.white).frame(width: 5, height: 5)
        .shadow(color: .black, radius: 1)
        .offset(x: point.x * radius, y: point.y * radius)
    }
    .frame(width: size, height: size)
    .contentShape(Circle())
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged(drag)
        .onEnded { _ in
          origin = nil
          dragPoint = nil
        })
  }

  private func drag(_ drag: DragGesture.Value) {
    let base = origin ?? chroma
    origin = base
    let target: CGPoint
    if NSEvent.modifierFlags.contains(.shift) {
      target = CGPoint(
        x: base.point.x + drag.translation.width / (radius * 10),
        y: base.point.y + drag.translation.height / (radius * 10))
    } else {
      target = CGPoint(
        x: (drag.location.x - size / 2) / radius, y: (drag.location.y - size / 2) / radius)
    }
    let values = base.values(at: target)
    dragPoint = Chroma(range: base.range, rgb: values).point
    update(values)
  }
}
