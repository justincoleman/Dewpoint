import Foundation

/// When a room should get attention. Set per sensor.
public struct AlertLimits: Codable, Equatable, Sendable {
  public var dampAbove = 60
  public var dryBelow = 30
  public var coldBelow = 4.0
  public var enabled = true
  public init() {}
}

/// Something worth telling the person about, found in the hourly history.
public struct RoomEvent: Codable, Equatable, Identifiable, Sendable {
  public enum Kind: String, Codable, Sendable { case damp, dry, cold, jump, drop }
  public let kind: Kind
  public let start: Date
  /// The end of the last hour it was seen in.
  public fileprivate(set) var end: Date
  /// Hours actually recorded, which can be fewer than from start to end.
  public fileprivate(set) var hours: Int
  /// The highest or lowest value. Percent, or °C for cold and drop.
  public fileprivate(set) var extreme: Double
  public var id: String { kind.rawValue + String(start.timeIntervalSince1970) }

  /// A room hovering around its limit is one event, not one every other hour.
  private static let join: TimeInterval = 6 * 3600

  /// Whether this is the same event as one seen earlier, perhaps grown since.
  func continues(_ seen: RoomEvent) -> Bool {
    let reach = kind == .jump || kind == .drop ? -1 : Self.join
    return kind == seen.kind && start.timeIntervalSince(seen.end) <= reach
      && seen.start.timeIntervalSince(end) <= reach
  }

  /// Whether it has become worth showing again: clearly worse, or a day longer and
  /// twice as long.
  func outgrew(_ seen: RoomEvent) -> Bool {
    let worse: Bool
    switch kind {
    case .damp, .jump: worse = extreme >= seen.extreme + 5
    case .dry: worse = extreme <= seen.extreme - 5
    // Pipes can freeze from 0 degrees, so crossing it always counts.
    case .cold: worse = extreme <= seen.extreme - 2 || (extreme <= 0 && seen.extreme > 0)
    case .drop: worse = extreme >= seen.extreme + 2
    }
    return worse || hours >= max(seen.hours + 24, seen.hours * 2)
  }

  /// Finds events still going on after `since` that weren't dismissed, oldest first. Works from hourly
  /// averages with at least ten readings, so a brief spike isn't an event.
  public static func find(
    _ hours: [HourSummary], limits: AlertLimits, since: Date,
    dismissed: [RoomEvent] = []
  ) -> [RoomEvent] {
    guard limits.enabled else { return [] }
    let hours = hours.filter { $0.count >= 10 }
    var events = [RoomEvent]()
    func extend(_ kind: Kind, _ hour: HourSummary, _ value: Double) {
      let end = hour.time.addingTimeInterval(3600)
      if let i = events.lastIndex(where: { $0.kind == kind }),
        hour.time.timeIntervalSince(events[i].end) <= join
      {
        events[i].end = end
        events[i].hours += 1
        events[i].extreme =
          kind == .damp ? max(events[i].extreme, value) : min(events[i].extreme, value)
      } else {
        events.append(RoomEvent(kind: kind, start: hour.time, end: end, hours: 1, extreme: value))
      }
    }
    var previous: HourSummary?
    for hour in hours {
      if hour.humidity >= Double(limits.dampAbove) {
        extend(.damp, hour, Double(hour.highHumidity))
      }
      if hour.humidity < Double(limits.dryBelow) { extend(.dry, hour, Double(hour.lowHumidity)) }
      if hour.celsius < limits.coldBelow { extend(.cold, hour, hour.lowCelsius) }
      if let previous, hour.hour == previous.hour + 1 {
        let end = hour.time.addingTimeInterval(3600)
        let rise = hour.humidity - previous.humidity
        if rise >= 8 {
          events.append(
            RoomEvent(kind: .jump, start: hour.time, end: end, hours: 1, extreme: rise))
        }
        let fall = previous.celsius - hour.celsius
        if fall >= 4 {
          events.append(
            RoomEvent(kind: .drop, start: hour.time, end: end, hours: 1, extreme: fall))
        }
      }
      previous = hour
    }
    return events.filter { event in
      event.end >= since && !dismissed.contains { event.continues($0) && !event.outgrew($0) }
    }.sorted { $0.start < $1.start }
  }
}
