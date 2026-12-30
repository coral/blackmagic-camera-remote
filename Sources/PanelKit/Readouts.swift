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

public struct Digits: View {
  private let text: String
  private let height: CGFloat
  private let color: Color

  public init(_ text: String, height: CGFloat = 22, color: Color = .white) {
    self.text = text
    self.height = height
    self.color = color
  }

  private static let segments: [Character: Int] = [
    "0": 0x3f, "1": 0x06, "2": 0x5b, "3": 0x4f, "4": 0x66,
    "5": 0x6d, "6": 0x7d, "7": 0x07, "8": 0x7f, "9": 0x6f,
    "-": 0x40, "+": 0x40, "°": 0x63, "F": 0x71, "A": 0x77,
    "E": 0x79, "H": 0x76, "L": 0x38, "P": 0x73, "U": 0x3e,
  ]

  private func width(_ character: Character) -> CGFloat {
    switch character {
    case ".", ",": 0.18
    case ":", ";", "/": 0.36
    default: 0.69
    }
  }

  private static let bar = Path { path in
    path.move(to: .zero)
    path.addLine(to: CGPoint(x: 4.5, y: -4.5))
    path.addLine(to: CGPoint(x: 38.5, y: -4.5))
    path.addLine(to: CGPoint(x: 43, y: 0))
    path.addLine(to: CGPoint(x: 38.5, y: 4.5))
    path.addLine(to: CGPoint(x: 4.5, y: 4.5))
    path.closeSubpath()
  }

  private func draw(_ character: Character, _ context: inout GraphicsContext) {
    func dot(_ x: CGFloat, _ y: CGFloat) {
      context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 10, height: 10)), with: .color(color))
    }
    switch character {
    case ".", ",": dot(1, 89)
    case ":", ";":
      dot(12, 26)
      dot(9, 66)
    case "/":
      var path = Path()
      path.move(to: CGPoint(x: 28, y: 3))
      path.addLine(to: CGPoint(x: 6, y: 97))
      context.stroke(path, with: .color(color.opacity(0.5)), lineWidth: 5)
    default:
      guard let mask = Self.segments[character] else { return }
      context.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.08, d: 1, tx: 8, ty: 0))
      let bars = [(7, 5), (51, 6), (51, 51), (7, 95), (6, 51), (6, 6), (7, 50)]
      for (index, point) in bars.enumerated() {
        let on = mask & (1 << index) != 0
        var transform = CGAffineTransform(translationX: CGFloat(point.0), y: CGFloat(point.1))
        if index != 0 && index != 3 && index != 6 {
          transform = transform.rotated(by: .pi / 2)
        }
        context.fill(Self.bar.applying(transform), with: .color(on ? color : .white.opacity(0.052)))
      }
      if character == "+" {
        context.fill(Path(CGRect(x: 24, y: 28, width: 9, height: 44)), with: .color(color))
      }
    }
  }

  public var body: some View {
    let units = text.reduce(0.0) { $0 + width($1) }
    Canvas { context, bounds in
      let size = min(bounds.height, bounds.width / max(0.1, units))
      context.translateBy(x: (bounds.width - size * units) / 2, y: (bounds.height - size) / 2)
      context.scaleBy(x: size / 100, y: size / 100)
      for char in text {
        var digit = context
        draw(char, &digit)
        context.translateBy(x: width(char) * 100, y: 0)
      }
    }
    .frame(idealWidth: units * height, maxWidth: units * height)
    .frame(height: height)
    .shadow(color: color.opacity(0.32), radius: 1.4)
    .padding(.horizontal, 5)
    .padding(.vertical, 4)
    .background(
      RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.033))
        .shadow(color: .white.opacity(0.15), radius: 0.3, y: 0.8)
    )
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(text)
  }
}
