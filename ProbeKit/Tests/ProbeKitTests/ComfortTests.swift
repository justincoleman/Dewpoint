import ProbeKit
import Testing

@Test func comfortZones() {
  #expect(
    [0, 29, 30, 47, 59, 60, 100].map { Comfort(humidity: $0) }
      == [.dry, .dry, .comfortable, .comfortable, .comfortable, .damp, .damp])
  // The dial draws the zones end to end, so they must agree with the labels.
  for zone in Comfort.allCases {
    #expect(Comfort(humidity: Int(zone.humidity.lowerBound)) == zone)
    #expect(Comfort(humidity: Int(zone.humidity.upperBound) - 1) == zone)
  }
}
