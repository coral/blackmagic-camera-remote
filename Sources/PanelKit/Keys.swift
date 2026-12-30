import SwiftUI

public struct KeyStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  private let lit: Bool
  private let color: Color

  public init(lit: Bool = false, color: Color = .orange) {
    self.lit = lit
    self.color = color
  }

  public func makeBody(configuration: Configuration) -> some View {
    let active = enabled && (lit || configuration.isPressed)
    let pressed = enabled && configuration.isPressed
    let key = RoundedRectangle(cornerRadius: 4, style: .continuous)
    let tint = active ? color : Color(white: 0.195)
    return configuration.label
      .foregroundStyle(active ? Color.black.opacity(0.88) : .white.opacity(0.93))
      .font(.system(size: 10, weight: .bold))
      .background {
        key.fill(tint)
          .overlay(
            key.fill(
              LinearGradient(
                colors: [.white.opacity(0.11), .clear, .black.opacity(0.13)], startPoint: .top,
                endPoint: .bottom))
          )
          .overlay(key.strokeBorder(.white.opacity(active ? 0.44 : 0.09), lineWidth: 0.7))
          .shadow(color: .black.opacity(0.9), radius: pressed ? 0 : 1, y: pressed ? 0 : 1.6)
      }
      .offset(y: pressed ? 1 : 0)
      .background {
        key.inset(by: -1.4).fill(.black.opacity(0.86))
          .shadow(
            color: active ? color.opacity(0.52) : .white.opacity(0.16), radius: active ? 4 : 0.3,
            y: 0.7)
      }
      .contentShape(Rectangle())
      .opacity(enabled ? 1 : 0.45)
  }
}

public struct Key: View {
  private let title: String
  private let lit: Bool
  private let color: Color
  private let width: CGFloat
  private let action: () -> Void

  public init(
    title: String, lit: Bool = false, color: Color = .orange, width: CGFloat = 54,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.lit = lit
    self.color = color
    self.width = width
    self.action = action
  }

  public var body: some View {
    Button(action: action) { Text(title).frame(width: width, height: 24) }
      .buttonStyle(KeyStyle(lit: lit, color: color))
  }
}

/// An engraved divider.
public struct Rule: View {
  public init() {}

  public var body: some View {
    VStack(spacing: 0) {
      Color.black.opacity(0.8).frame(height: 1)
      Color.white.opacity(0.13).frame(height: 1)
    }
  }
}

/// Selects one of the listed values with arrows or from a popover.
public struct StepDisplay: View {
  private let name: String
  private let value: Double
  private let options: [Double]
  private let scale: Double
  private let set: (Double) -> Void
  @State private var showing = false

  /// - Parameter scale: Divides values for display.
  public init(
    name: String, value: Double, options: [Double], scale: Double = 1,
    set: @escaping (Double) -> Void
  ) {
    self.name = name
    self.value = value
    self.options = options
    self.scale = scale
    self.set = set
  }

  public var body: some View {
    VStack(spacing: 5) {
      Text(name).tracking(0.7)
      HStack(spacing: 2) {
        arrow(-1)
        Button {
          showing = true
        } label: {
          Digits(number(value / scale), height: 20)
            .frame(width: 99, height: 34)
            .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showing) { list }
        arrow(1)
      }
    }
    .frame(maxWidth: .infinity)
  }

  private var list: some View {
    ScrollView {
      VStack(spacing: 2) {
        ForEach(options, id: \.self) { option in
          Button {
            showing = false
            set(option)
          } label: {
            Text(number(option / scale)).monospacedDigit()
              .frame(width: 95, height: 22)
              .background(value == option ? Color.orange.opacity(0.35) : .clear)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      .padding(4)
    }
    .frame(width: 116, height: min(240, CGFloat(options.count * 24 + 8)))
  }

  private func arrow(_ sign: Double) -> some View {
    let next = options.filter { ($0 - value) * sign > 0 }
      .min { abs($0 - value) < abs($1 - value) }
    return Button {
      if let next { set(next) }
    } label: {
      Image(systemName: sign > 0 ? "chevron.up" : "chevron.down").frame(width: 24, height: 29)
    }
    .buttonStyle(KeyStyle())
    .disabled(next == nil)
  }
}
