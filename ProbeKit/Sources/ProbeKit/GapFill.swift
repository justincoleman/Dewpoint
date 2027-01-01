import Foundation

/// The rules for filling gaps without anyone reviewing the download first.
extension Room {
  /// Whether readings are missing that the sensor may still hold. Only looks at
  /// time since the last completed fill, because what was missing after that,
  /// such as hours with a dead battery, the sensor doesn't have either.
  public func needsFill(at now: Date, minimum: TimeInterval = 600) -> Bool {
    var previous = now.addingTimeInterval(-86400)
    if let filledThrough, filledThrough <= now { previous = max(previous, filledThrough) }
    for sample in history where sample.time > previous {
      if sample.time.timeIntervalSince(previous) >= minimum { return true }
      previous = sample.time
    }
    return false
  }

  /// Whether a download matches what the phone heard itself. A wrong clock or a
  /// misread format would otherwise end up in the permanent history.
  public func agrees(with download: [Sample]) -> Bool {
    guard let newest = download.last,
      abs(newest.time.timeIntervalSince(latest.time)) <= 300,
      abs(newest.celsius - latest.celsius) <= 2, abs(newest.humidity - latest.humidity) <= 10
    else { return false }
    func minute(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 60)) }
    let heard = Dictionary(history.map { (minute($0.time), $0) }, uniquingKeysWith: { a, _ in a })
    let pairs = download.compactMap { sample in heard[minute(sample.time)].map { (sample, $0) } }
    guard !pairs.isEmpty else { return true }
    func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    return median(pairs.map { abs($0.0.celsius - $0.1.celsius) }) <= 1
      && median(pairs.map { Double(abs($0.0.humidity - $0.1.humidity)) }) <= 5
  }
}
