import Foundation
import Testing

@testable import ProbeKit

private func sample(_ minute: Double, _ humidity: Int, _ celsius: Double = 20) -> Sample {
  Sample(
    time: Date(timeIntervalSince1970: minute * 60), celsius: celsius, humidity: humidity,
    battery: "Good")
}

@Test func trendAveragesBuckets() {
  let points = Trend.points(
    [sample(0, 40, 20), sample(1, 44, 22), sample(5, 50, 25)],
    from: Date(timeIntervalSince1970: 0), bucket: 300)
  #expect(points.map(\.humidity) == [42, 50])
  #expect(points.map(\.celsius) == [21, 25])
  #expect(points[0].time == Date(timeIntervalSince1970: 30))
  #expect(points.map(\.segment) == [0, 0])
}

@Test func trendBreaksAtGaps() {
  // The gap falls inside one bucket, so it must split that bucket too.
  let points = Trend.points(
    [sample(0, 40), sample(1, 40), sample(9, 60)],
    from: Date(timeIntervalSince1970: 0), bucket: 600)
  #expect(points.map(\.humidity) == [40, 60])
  #expect(points.map(\.segment) == [0, 1])
}

@Test func trendDropsOldSamples() {
  let start = Date(timeIntervalSince1970: 120)
  #expect(Trend.points([sample(1, 40), sample(2, 41)], from: start, bucket: 60).count == 1)
  #expect(Trend.points([], from: start, bucket: 60).isEmpty)
}

@Test func trendDomain() {
  #expect(Trend.domain(low: 47, high: 47, minimumSpan: 10) == 42...52)
  #expect(Trend.domain(low: 30, high: 50, minimumSpan: 10) == 28...52)
}
