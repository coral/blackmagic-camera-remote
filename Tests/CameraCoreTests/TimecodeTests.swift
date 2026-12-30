import Foundation
import Testing

@testable import CameraCore

@Test func interpolatesBetweenPackets() {
  var clock = TimecodeClock()
  let t = ContinuousClock.now
  clock.receive("12:21:12:05", rate: "59.94", at: t)
  #expect(!clock.running)
  clock.receive("12:21:12:10", rate: "59.94", at: t + .milliseconds(84))
  #expect(clock.display(at: t + .milliseconds(120)) == "12:21:12:12")
  clock.receive("12:21:12:15", rate: "59.94", at: t + .milliseconds(191))
  #expect(clock.display(at: t + .milliseconds(191)) == "12:21:12:16")
  #expect(clock.display(at: t + .seconds(5)) == clock.display(at: clock.expires))
  clock.receive("12:21:12:15", rate: "59.94", at: t + .seconds(6))
  #expect(!clock.running)
  #expect(clock.display() == "12:21:12:15")
}

@Test func rolloverAndDropFrame() {
  for (a, b, c, rate) in [
    ("23:59:59:20", "23:59:59:22", "00:00:00:00", "24"),
    ("00:00:59;26", "00:00:59;28", "00:01:00;02", "29.97"),
    ("00:09:59;56", "00:09:59;58", "00:10:00;00", "59.94"),
    ("00:00:59;56", "00:00:59;58", "00:01:00;04", "59.94"),
  ] {
    var clock = TimecodeClock()
    let t = ContinuousClock.now
    let elapsed = Duration.seconds(2.1 / Double(rate)!)
    clock.receive(a, rate: rate, at: t)
    clock.receive(b, rate: rate, at: t + elapsed)
    #expect(clock.display(at: t + elapsed + elapsed) == c)
  }
}

@Test func discontinuity() {
  var clock = TimecodeClock()
  let t = ContinuousClock.now
  clock.receive("02:00:00:00", rate: "25", at: t)
  clock.receive("02:00:00:05", rate: "25", at: t + .milliseconds(200))
  #expect(clock.running)
  clock.receive("00:00:00:00", rate: "25", at: t + .milliseconds(250))
  #expect(clock.display(at: t + .milliseconds(300)) == "00:00:00:00")
  clock.receive("00:00:00:05", rate: "24", at: t + .milliseconds(450))
  #expect(!clock.running)
  clock.receive(nil, rate: nil)
  #expect(clock.display() == nil)
}
