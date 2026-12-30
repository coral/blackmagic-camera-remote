import Testing

@testable import BMRemote

@Test func inputCapabilities() {
  let line = AudioInput([
    "capabilities": [["PhantomPower": false]], "gainRange": ["Min": 0, "Max": 0],
  ])
  #expect(line.range == nil)
  #expect(!line.capabilities.yes("PhantomPower"))
  let mic = AudioInput([
    "capabilities": ["PhantomPower": true], "gainRange": ["Min": -12, "Max": 42],
  ])
  #expect(mic.range == -12...42)
  #expect(mic.capabilities.yes("PhantomPower"))
}
