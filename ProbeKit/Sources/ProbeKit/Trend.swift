import Foundation

/// One plotted chart position. Points in the same segment join into a line.
public struct TrendPoint: Identifiable, Codable, Equatable, Sendable {
  public let time: Date
  public let celsius: Double
  public let humidity: Double
  public let segment: Int
  public var id: Date { time }
}

public enum Trend {
  /// Averages time-ordered samples into buckets, starting a new segment after
  /// any gap so the chart never draws a line across missing readings.
  public static func points(
    _ samples: [Sample], from start: Date, bucket: TimeInterval, gap: TimeInterval = 300
  ) -> [TrendPoint] {
    var points = [TrendPoint]()
    var pending = [Sample]()
    var segment = 0
    func slot(_ sample: Sample) -> Double { floor(sample.time.timeIntervalSince1970 / bucket) }
    func flush() {
      guard let first = pending.first else { return }
      let count = Double(pending.count)
      let offset = pending.reduce(0) { $0 + $1.time.timeIntervalSince(first.time) } / count
      points.append(
        TrendPoint(
          time: first.time.addingTimeInterval(offset),
          celsius: pending.reduce(0) { $0 + $1.celsius } / count,
          humidity: pending.reduce(0) { $0 + Double($1.humidity) } / count,
          segment: segment))
      pending = []
    }
    for sample in samples where sample.time >= start {
      if let last = pending.last {
        let broken = sample.time.timeIntervalSince(last.time) > gap
        if broken || slot(sample) != slot(last) { flush() }
        if broken { segment += 1 }
      }
      pending.append(sample)
    }
    flush()
    return points
  }

  /// The reading closest to a touch, if there is one within reach.
  public static func nearest<T>(
    _ items: [T], at time: KeyPath<T, Date>, to date: Date, within reach: TimeInterval
  ) -> T? {
    func distance(_ item: T) -> TimeInterval { abs(item[keyPath: time].timeIntervalSince(date)) }
    return items.min { distance($0) < distance($1) }.flatMap { distance($0) <= reach ? $0 : nil }
  }

  /// How high the plotted line is at a date. Past an end or inside a gap, it's the
  /// closest point.
  public static func level(
    of points: [TrendPoint], at date: Date, _ value: (TrendPoint) -> Double
  ) -> Double? {
    guard let next = points.firstIndex(where: { $0.time >= date }) else {
      return points.last.map(value)
    }
    guard next > 0 else { return value(points[0]) }
    let (a, b) = (points[next - 1], points[next])
    let share = date.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
    guard a.segment == b.segment else { return value(share < 0.5 ? a : b) }
    return value(a) + (value(b) - value(a)) * share
  }

  /// A padded axis range at least `minimumSpan` wide, so small changes stay small.
  public static func domain(low: Double, high: Double, minimumSpan: Double) -> ClosedRange<Double> {
    let span = max((high - low) * 1.2, minimumSpan)
    let middle = (low + high) / 2
    return (middle - span / 2)...(middle + span / 2)
  }
}
