import Foundation

/// A camera frame address and its phase on the Mac's monotonic clock.
/// Corrections change the rate slightly, so network jitter can't rewind the display.
public struct TimecodeClock {
  private struct Rate: Equatable {
    let nominal: Int
    let fps: Double
    let drop: Int

    init?(_ text: String, dropFrame: Bool) {
      guard let rate = Double(text), (1...240).contains(rate) else { return nil }
      nominal = Int(rate.rounded())
      let fractional = Double(nominal) * 1000 / 1001
      fps = abs(rate - fractional) < 0.005 ? fractional : rate
      drop = dropFrame && (nominal == 30 || nominal == 60) ? nominal / 15 : 0
    }

    var tenMinutes: Int { nominal * 600 - drop * 9 }
    var day: Int { tenMinutes * 144 }
    /// How many frames a report may be off before it counts as a jump.
    var tolerance: Double { max(3, fps * 0.1) }

    func frames(_ text: String) -> Int? {
      let parts = text.split { $0 == ":" || $0 == ";" }.compactMap { Int($0) }
      guard parts.count == 4, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]),
        (0..<60).contains(parts[2]), (0..<nominal).contains(parts[3])
      else { return nil }
      let minutes = parts[0] * 60 + parts[1]
      return (minutes * 60 + parts[2]) * nominal + parts[3] - drop * (minutes - minutes / 10)
    }

    func label(_ frame: Int) -> String {
      let n = frame % day
      // Drop frame omits the first 2 (or 4) labels every minute except each tenth.
      let minutes = 9 * (n / tenMinutes) + max(0, n % tenMinutes - drop) / (60 * nominal - drop)
      let address = n + drop * minutes
      let seconds = address / nominal
      return String(
        format: drop == 0 ? "%02d:%02d:%02d:%02d" : "%02d:%02d:%02d;%02d",
        seconds / 3600, seconds / 60 % 60, seconds % 60, address % nominal)
    }
  }

  private var rate: Rate?
  private var sample = 0
  private var phase = 0.0
  private var speed = 0.0
  private var anchor = ContinuousClock.now
  private var horizon = 0.0
  private var raw: String?

  public var running: Bool { speed > 0 }
  public var expires: ContinuousClock.Instant { anchor.advanced(by: .seconds(horizon)) }

  private func elapsed(_ now: ContinuousClock.Instant) -> Double {
    max(0, anchor.duration(to: now) / .seconds(1))
  }

  mutating func receive(
    _ text: String?, rate fps: String?, at now: ContinuousClock.Instant = .now,
    polling: Bool = false
  ) {
    raw = text
    guard let text, let fps, let next = Rate(fps, dropFrame: text.contains(";")),
      let frame = next.frames(text)
    else {
      rate = nil
      speed = 0
      return
    }
    let age = elapsed(now)
    let predicted = phase + speed * age
    let delta = (frame - sample + next.day) % next.day
    let error = (Double(frame) - predicted).remainder(dividingBy: Double(next.day))
    if rate == next, running, age <= horizon, delta > 0, abs(error) <= next.tolerance {
      phase = predicted.truncatingRemainder(dividingBy: Double(next.day))
      speed = next.fps + min(2, max(-2, error * 2))
    } else {
      // Wait for motion on startup and after a seek. A repeated sample means pause.
      let advancing =
        rate == next && delta > 0 && abs(Double(delta) - next.fps * age) <= next.tolerance
      phase = Double(frame)
      speed = advancing ? next.fps : 0
    }
    anchor = now
    rate = next
    sample = frame
    horizon = polling ? 4 : 0.5
  }

  /// Starts over at another rate, showing the last report until a new one arrives.
  mutating func restart(rate: String?) {
    let text = raw
    self = Self()
    receive(text, rate: rate)
  }

  /// The timecode to show at a time, or the last report if it isn't running.
  public func display(at now: ContinuousClock.Instant = .now) -> String? {
    guard let rate, running else { return raw }
    return rate.label(Int(phase + min(horizon, elapsed(now)) * speed))
  }
}
