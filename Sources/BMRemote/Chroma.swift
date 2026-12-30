import Foundation
import PanelKit

/// Maps an RGB correction to a point on a color wheel.
///
/// The wheel changes chroma in the constant-RGB-average plane. The camera keeps
/// an independent fourth component (luma) for each correction.
struct Chroma {
  static let keys = ["red", "green", "blue"]
  /// The angle of red, clockwise from the right.
  static let start = -105.0 * Double.pi / 180
  let range: ClosedRange<Double>
  let rgb: [Double]

  private var mean: Double { rgb.reduce(0, +) / 3 }

  private func direction(_ angle: Double) -> [Double] {
    [0.0, 1, 2].map { cos(angle - Self.start + $0 * 2 * .pi / 3) }
  }

  /// The distance along a ray to its first channel limit.
  private func extent(_ ray: [Double]) -> Double {
    ray.map { $0 > 0 ? (range.upperBound - mean) / $0 : (mean - range.lowerBound) / -$0 }.min() ?? 0
  }

  /// The RGB values at a point, where the rim has a radius of 1 and is as far as
  /// the channels go. A quadratic response leaves extra travel around neutral
  /// for small corrections.
  func values(at point: CGPoint) -> [Double] {
    let ray = direction(atan2(point.y, point.x))
    let scale = max(0, extent(ray)) * min(1, point.x * point.x + point.y * point.y)
    return ray.map { (mean + $0 * scale).clamped(to: range) }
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
