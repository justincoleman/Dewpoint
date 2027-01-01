import Foundation

/// The rules for filling gaps without anyone reviewing the download first.
extension Room {
  /// How many minutes to ask the sensor for, or nil when nothing is missing. Only
  /// looks at time since the last completed fill, because what was missing after
  /// that, such as hours with a dead battery, the sensor doesn't have either.
  public func fillRequest(at now: Date, minimum: TimeInterval = 600) -> Int? {
    let longest = HistoryMode.longest
    var start = now.addingTimeInterval(-60 * Double(longest))
    if let filledThrough, filledThrough <= now { start = max(start, filledThrough) }
    var previous = start
    for sample in history where sample.time > previous {
      if sample.time.timeIntervalSince(previous) >= minimum {
        // A day at least, and an hour of overlap to check the download against.
        return min(max(Int(now.timeIntervalSince(start) / 60) + 60, 1440), longest)
      }
      previous = sample.time
    }
    return nil
  }

  /// Whether a download matches what the phone heard itself. A wrong clock or a
  /// misread format would otherwise end up in the permanent history.
  public func agrees(with download: [Sample], archive: [HourSummary] = []) -> Bool {
    guard let newest = download.last,
      abs(newest.time.timeIntervalSince(latest.time)) <= 300,
      abs(newest.celsius - latest.celsius) <= 2, abs(newest.humidity - latest.humidity) <= 10
    else { return false }
    func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    // Older hours only exist in the archive. A shifted clock shows up there.
    let known = Dictionary(
      archive.filter { $0.count >= 20 }.map { ($0.hour, $0) }, uniquingKeysWith: { a, _ in a })
    let hours = HourSummary.hours(download).filter { $0.count >= 20 }
      .compactMap { hour in known[hour.hour].map { (hour, $0) } }
    if hours.count >= 3 {
      guard median(hours.map { abs($0.0.celsius - $0.1.celsius) }) <= 1,
        median(hours.map { abs($0.0.humidity - $0.1.humidity) }) <= 5
      else { return false }
    }
    func minute(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 60)) }
    let heard = Dictionary(history.map { (minute($0.time), $0) }, uniquingKeysWith: { a, _ in a })
    let pairs = download.compactMap { sample in heard[minute(sample.time)].map { (sample, $0) } }
    guard !pairs.isEmpty else { return true }
    return median(pairs.map { abs($0.0.celsius - $0.1.celsius) }) <= 1
      && median(pairs.map { Double(abs($0.0.humidity - $0.1.humidity)) }) <= 5
  }
}
