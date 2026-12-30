import CoreGraphics
import Foundation
import Testing

@testable import BMRemote

@Test func neutralAndBounds() {
  let wheel = Chroma(range: 0...16, rgb: [1, 1, 1])
  #expect(wheel.values(at: .zero) == [1, 1, 1])
  #expect(wheel.point == .zero)
  for angle in stride(from: 0.0, to: Double.pi * 2, by: 0.1) {
    let channels = wheel.values(at: CGPoint(x: 2 * cos(angle), y: 2 * sin(angle)))
    #expect(channels.allSatisfy { wheel.range.contains($0) })
    #expect(abs(channels.reduce(0, +) - 3) < 1e-10)
  }
}

@Test func chromaRoundTrip() {
  for rgb in [[-1.2, 0.6, 0.3], [1, 0.5, 0], [2, -2, 2], [0, 0, 0]] {
    let wheel = Chroma(range: -2...2, rgb: rgb)
    let reconstructed = wheel.values(at: wheel.point)
    for i in 0..<3 { #expect(abs(rgb[i] - reconstructed[i]) < 1e-10) }
  }
}
