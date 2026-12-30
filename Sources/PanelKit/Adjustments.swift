import SwiftUI

extension Comparable {
  public func clamped(to range: ClosedRange<Self>) -> Self {
    min(range.upperBound, max(range.lowerBound, self))
  }
}

private struct Adjustment {
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  var neutral: Double?
  var span: Double { range.upperBound - range.lowerBound }
  var fraction: Double { span > 0 ? ((value - range.lowerBound) / span).clamped(to: 0...1) : 0 }

  func set(_ target: Double) {
    guard step > 0 else { return }
    let rounded = range.lowerBound + ((target - range.lowerBound) / step).rounded() * step
    let result = rounded.clamped(to: range)
    if result != value { value = result }
  }
}

private struct TrackingArea: NSViewRepresentable {
  let model: Adjustment
  let travel: CGFloat
  @Environment(\.isEnabled) var enabled

  final class Input: NSView {
    var model: Adjustment?
    var travel: CGFloat = 160
    var start: Double?
    var wheel: Double = 0
    var lastWheelTime: TimeInterval = 0
    var previousY: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The panel moves by its background, which includes any view that allows it.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
      guard let model else { return }
      if event.clickCount == 2, let neutral = model.neutral {
        model.set(neutral)
        return
      }
      start = model.value
      previousY = event.locationInWindow.y
    }

    override func mouseDragged(with event: NSEvent) {
      guard let model, let start else { return }
      let y = event.locationInWindow.y
      let delta = (y - previousY) / max(1, travel) * model.span
      let next = start + delta * (event.modifierFlags.contains(.shift) ? 0.1 : 1.0)
      previousY = y
      self.start = next.clamped(to: model.range)
      model.set(next)
    }

    override func mouseUp(with event: NSEvent) { start = nil }

    override func scrollWheel(with event: NSEvent) {
      guard let model else {
        super.scrollWheel(with: event)
        return
      }
      guard event.momentumPhase.isEmpty else { return }
      if event.timestamp - lastWheelTime > 0.25 { wheel = 0 }
      lastWheelTime = event.timestamp
      wheel += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 8 : event.scrollingDeltaY
      let steps = wheel.rounded(.towardZero)
      wheel -= steps
      if steps != 0 { model.set(model.value + steps * model.step) }
    }
  }

  func makeNSView(context: Context) -> Input { Input() }
  func updateNSView(_ view: Input, context: Context) {
    view.travel = travel
    view.model = enabled ? model : nil
  }
}

extension View {
  fileprivate func adjustable(_ model: Adjustment, travel: CGFloat) -> some View {
    overlay(TrackingArea(model: model, travel: travel))
      .accessibilityElement(children: .ignore)
      .accessibilityValue(model.value.formatted())
      .accessibilityAdjustableAction { action in
        model.set(model.value + (action == .increment ? model.step : -model.step))
      }
      .focusable()
      .onMoveCommand { direction in
        model.set(
          model.value + (direction == .up || direction == .right ? model.step : -model.step))
      }
  }
}

public struct Knob: View {
  private let model: Adjustment
  private let size: CGFloat
  @Environment(\.isEnabled) private var enabled

  public init(
    value: Binding<Double>, range: ClosedRange<Double>, step: Double, size: CGFloat = 44,
    neutral: Double? = nil
  ) {
    self.model = Adjustment(value: value, range: range, step: step, neutral: neutral)
    self.size = size
  }

  public var body: some View {
    ZStack {
      Canvas { context, bounds in
        context.translateBy(x: bounds.width * 0.5, y: bounds.height * 0.5)
        context.rotate(by: .degrees(-138))
        for index in 0...32 {
          let major = index % 4 == 0
          var line = Path()
          line.move(to: CGPoint(x: 0, y: -size * 0.409))
          line.addLine(to: CGPoint(x: 0, y: -size * (major ? 0.50 : 0.462)))
          let lit = Double(index) / 32 <= model.fraction
          context.stroke(
            line, with: .color(lit ? Color(red: 1, green: 0.66, blue: 0.25) : .white.opacity(0.38)),
            lineWidth: major ? 1.4 : 0.7)
          context.rotate(by: .degrees(276 / 32))
        }
      }
      Circle()
        .fill(
          LinearGradient(colors: [Color(white: 0.34), .black], startPoint: .top, endPoint: .bottom)
        )
        .padding(size * 0.12)
        .shadow(color: .black.opacity(0.8), radius: 2, y: 2)
      Circle()
        .fill(
          LinearGradient(
            colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .topLeading,
            endPoint: .bottomTrailing)
        )
        .padding(size * 0.17)
        .offset(y: -size * 0.035)
      Capsule().fill(.white)
        .frame(width: max(1.5, size * 0.048), height: size * 0.20)
        .offset(y: -size * 0.245)
        .rotationEffect(.degrees(-138 + 276 * model.fraction))
    }
    .frame(width: size, height: size)
    .adjustable(model, travel: 170)
    .opacity(enabled ? 1 : 0.4)
  }
}

public struct Fader: View {
  private let model: Adjustment

  public init(value: Binding<Double>, range: ClosedRange<Double>) {
    self.model = Adjustment(value: value, range: range, step: 0.1)
  }

  public var body: some View {
    GeometryReader { geo in
      let travel = max(1, geo.size.height - 34)
      let y = 17 + (1 - model.fraction) * travel
      ZStack {
        Canvas { context, bounds in
          let count = max(2, Int(travel / 40))
          for index in 0...(count * 4) {
            let ratio = CGFloat(index) / CGFloat(count * 4)
            let major = index % 4 == 0
            let tickY = 17 + travel * ratio
            let length: CGFloat = major ? 10 : 5
            for sign: CGFloat in [-1, 1] {
              var line = Path()
              line.move(to: CGPoint(x: bounds.width * 0.5 + 9 * sign, y: tickY))
              line.addLine(to: CGPoint(x: bounds.width * 0.5 + (9 + length) * sign, y: tickY))
              context.stroke(line, with: .color(.white.opacity(major ? 0.6 : 0.22)), lineWidth: 1)
            }
            if major {
              let db = model.range.upperBound - ratio * model.span
              let label = Text(db.formatted(.number.precision(.fractionLength(0...1))))
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
              context.draw(
                label, at: CGPoint(x: bounds.width * 0.5 - 23, y: tickY), anchor: .trailing)
            }
          }
        }
        Capsule().fill(.black)
          .frame(width: 7, height: travel + 12)
          .shadow(color: .white.opacity(0.25), radius: 0.4, y: 1)
        RoundedRectangle(cornerRadius: 4)
          .fill(
            LinearGradient(
              colors: [
                Color(white: 0.8), Color(white: 0.48), Color(white: 0.74), Color(white: 0.32),
              ], startPoint: .top, endPoint: .bottom)
          )
          .frame(width: 34, height: 32)
          .overlay(Rectangle().fill(.black).frame(height: 2))
          .shadow(color: .black.opacity(0.9), radius: 2, y: 3)
          .position(x: geo.size.width / 2, y: y)
      }
      .adjustable(model, travel: travel)
    }
  }
}

public struct IrisLever: View {
  private let model: Adjustment
  public init(value: Binding<Double>) {
    model = Adjustment(value: value, range: 0...1, step: 0.005)
  }
  public var body: some View {
    ZStack {
      VStack(spacing: 5) {
        ForEach(0..<11, id: \.self) { i in
          Rectangle().fill(.white.opacity(i % 2 == 0 ? 0.6 : 0.25)).frame(
            width: i % 2 == 0 ? 53 : 45, height: 1)
        }
      }
      Capsule().fill(.black.gradient).frame(width: 25, height: 90)
        .overlay(Capsule().stroke(.white.opacity(0.15)))
      Circle().fill(
        LinearGradient(
          colors: [Color(white: 0.36), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
      )
      .frame(width: 40, height: 40).shadow(color: .black, radius: 3, y: 2)
      .overlay(Circle().stroke(.black, lineWidth: 1))
      .overlay(
        Circle().stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 3, dash: [1, 2]))
          .padding(7)
      )
      .overlay(Capsule().fill(.orange).frame(width: 3, height: 9).offset(y: -10))
      .offset(y: 30 - model.fraction * 60)
    }.frame(width: 58, height: 102).adjustable(model, travel: 60)
      .accessibilityLabel("Iris")
  }
}

public struct TrimTrack: View {
  private let model: Adjustment
  @State private var start: Double?

  public init(value: Binding<Double>, range: ClosedRange<Double>) {
    model = Adjustment(value: value, range: range, step: 0.001)
  }

  public var body: some View {
    GeometryReader { geo in
      let travel = max(1, geo.size.width - 10)
      ZStack(alignment: .leading) {
        Capsule().fill(.black).frame(height: 9)
        HStack(spacing: 0) {
          ForEach(0..<24, id: \.self) { _ in
            Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 6)
            Spacer(minLength: 0)
          }
        }
        .padding(.horizontal, 5)
        RoundedRectangle(cornerRadius: 2)
          .fill(
            LinearGradient(
              colors: [.gray, .white, .gray], startPoint: .leading, endPoint: .trailing)
          )
          .frame(width: 10, height: 14)
          .offset(x: travel * model.fraction)
      }
      .frame(height: 18)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { drag in
            let origin = start ?? model.value
            start = origin
            if NSEvent.modifierFlags.contains(.shift) {
              model.set(origin + drag.translation.width / travel * model.span / 10)
            } else {
              model.set(model.range.lowerBound + (drag.location.x - 5) / travel * model.span)
            }
          }
          .onEnded { _ in start = nil })
    }
    .frame(height: 18)
    .accessibilityElement()
    .accessibilityValue(number(model.value))
    .accessibilityAdjustableAction { direction in
      model.set(model.value + (direction == .increment ? 0.01 : -0.01))
    }
  }
}
