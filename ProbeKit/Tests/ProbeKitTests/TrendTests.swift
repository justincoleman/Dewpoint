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

@Test func trendLevelFollowsTheLine() {
  let start = Date(timeIntervalSince1970: 0)
  let points = Trend.points(
    [sample(0, 40), sample(10, 50), sample(30, 60)], from: start, bucket: 60, gap: 900)
  func level(_ minute: Double) -> Double? {
    Trend.level(of: points, at: start.addingTimeInterval(minute * 60)) { $0.humidity }
  }
  #expect(level(5) == 45)
  // The line breaks between 10 and 30, so the closer side counts.
  #expect(level(12) == 50 && level(28) == 60)
  #expect(level(-5) == 40 && level(40) == 60)
  #expect(Trend.level(of: [], at: start) { $0.humidity } == nil)
}
