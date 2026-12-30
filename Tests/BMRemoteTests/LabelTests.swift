import Testing

@testable import BMRemote

@Test(arguments: [
  ("BRaw:8_1", "BRAW 8:1"), ("BRaw:Q0", "BRAW Q0"), ("ProRes:HQ", "ProRes HQ"),
  ("ProRes:Original", "ProRes 422"), ("ProResRaw:ProResRaw", "ProRes RAW"),
  ("ProResRaw:ProResRaw_HQ", "ProRes RAW HQ"),
])
func codecLabels(codec: String, label: String) { #expect(codecLabel(codec) == label) }
