import Foundation

/// The battery level a sensor has settled on. Sensors broadcast Good, Medium or Low.
public struct BatteryRecord: Codable, Equatable, Sendable {
  public private(set) var level: String
  public private(set) var since: Date
  private var candidate: String?
  private var count = 0

  public init(level: String, since: Date) {
    self.level = level
    self.since = since
  }

  /// Medium counts, because it is the only early warning these sensors give.
  public var isWeak: Bool { Self.isWeak(level) }
  public static func isWeak(_ level: String) -> Bool { level == "Medium" || level == "Low" }

  /// Changes level only after several readings in a row agree, so that a brief
  /// dip, such as on a cold night, doesn't raise a warning.
  mutating func hear(_ value: String, at time: Date) {
    guard value != "Unknown" else { return }
    if value == level {
      candidate = nil
      count = 0
      return
    }
    count = value == candidate ? count + 1 : 1
    candidate = value
    if count >= 5 { self = BatteryRecord(level: value, since: time) }
  }
}

/// A notification to deliver if nothing newer replaces it first.
public struct Reminder: Equatable, Sendable {
  public enum Timing: Equatable, Sendable {
    case once(Date)
    /// Every day at this hour.
    case daily(hour: Int)
  }
  public let id: String
  public let title: String
  public let body: String
  public let timing: Timing
}

extension Room {
  public var weakBattery: BatteryRecord? { battery.flatMap { $0.isWeak ? $0 : nil } }

  /// Every identifier `reminders` can use, so that outdated ones can be removed.
  public var reminderIDs: [String] {
    ["battery", "quiet-1", "quiet-2"].map { $0 + "-" + id.uuidString }
  }

  /// Dewpoint can't listen while it's closed, so these are set in advance after
  /// each live reading, and only arrive when no later reading moves them.
  public var reminders: [Reminder] {
    guard let days = remindAfterDays, days > 0 else { return [] }
    var list = [Reminder]()
    if let weakBattery {
      let low = weakBattery.level == "Low"
      list.append(
        Reminder(
          id: reminderIDs[0], title: low ? "Replace the \(title) batteries" : "\(title) battery",
          body: low
            ? "The sensor’s battery is low. It may stop recording soon."
            : "The sensor’s battery is getting low. Replace it soon.",
          timing: .daily(hour: 18)))
    }
    for step in 1...2 {
      let span = days * step
      list.append(
        Reminder(
          id: reminderIDs[step], title: "No readings from \(title)",
          body:
            "Dewpoint hasn’t heard this sensor for \(span == 1 ? "a day" : "\(span) days"). Open Dewpoint near it. If nothing arrives, check its battery.",
          timing: .once(latest.time.addingTimeInterval(Double(span) * 86400))))
    }
    return list
  }
}
