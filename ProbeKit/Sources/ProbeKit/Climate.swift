import Foundation

public struct Sample: Codable, Equatable, Sendable {
  public let time: Date
  public let celsius: Double
  public let humidity: Int
  public let battery: String

  public static func decode(name: String, bytes: [UInt8], at time: Date = Date()) -> Sample? {
    // Core Bluetooth includes the two manufacturer ID bytes. The second
    // byte is part of the temperature, so don't strip a company header.
    let model = name.uppercased().prefix(while: { $0.isLetter || $0.isNumber })
    guard
      ["TP350", "TP350S", "TP357", "TP357S", "TP358", "TP358S", "TP359", "TP393"].contains(
        String(model)),
      bytes.count >= 6, [0xc2, 0x82].contains(bytes[0]), bytes[3] <= 100
    else { return nil }
    let raw = UInt16(bytes[1]) | UInt16(bytes[2]) << 8
    let degrees = Double(Int16(bitPattern: raw)) / 10
    guard (-50...100).contains(degrees) else { return nil }
    return Sample(
      time: time, celsius: degrees, humidity: Int(bytes[3]),
      battery: ["Low", "Medium", "Good", "Unknown"][Int(bytes[4] & 3)])
  }

  public var dewPoint: Double? {
    guard humidity > 0 else { return nil }
    let a = log(Double(humidity) / 100) + 17.62 * celsius / (243.12 + celsius)
    return 243.12 * a / (17.62 - a)
  }

  public func temperature(_ fahrenheit: Bool) -> String {
    Self.format(celsius, fahrenheit)
  }

  public static func format(_ c: Double, _ fahrenheit: Bool) -> String {
    String(format: "%.1f°%@", fahrenheit ? c * 1.8 + 32 : c, fahrenheit ? "F" : "C")
  }
}

public struct Room: Identifiable, Codable, Sendable {
  public let id: UUID
  public let name: String
  public var alias = ""
  public var title: String { alias.isEmpty ? name : alias }
  public private(set) var latest: Sample
  public private(set) var history: [Sample]
  /// Set by the person for their own sensor, because filling sets its clock.
  /// This and the properties below are optional so that older files still load.
  public var autoFill: Bool?
  /// When the sensor's stored readings were last added.
  public var filledThrough: Date?
  public private(set) var battery: BatteryRecord?
  /// Days without a live reading before a reminder. Zero means the person turned
  /// them off, and nil that they never chose.
  public var remindAfterDays: Int?
  public var reminds: Bool { (remindAfterDays ?? 0) > 0 }
  /// When batteries were replaced, oldest first.
  public private(set) var batteryChanges: [Date]?
  public var limits: AlertLimits?
  /// Alerts the person has seen.
  public private(set) var dismissed: [RoomEvent]?
  private var shortFills: Int?
  public init(id: UUID, name: String, sample: Sample) {
    self.id = id
    self.name = name
    latest = sample
    history = [sample]
    hearBattery(sample)
  }

  private mutating func hearBattery(_ value: Sample) {
    var record = battery ?? BatteryRecord(level: "Good", since: value.time)
    let wasWeak = record.isWeak
    record.hear(value.battery, at: value.time)
    battery = record
    if wasWeak && !record.isWeak { logBatteryChange(value.time) }
  }

  /// Ignores a second entry within a day, so logging by hand and noticing the new
  /// batteries count once.
  public mutating func logBatteryChange(_ date: Date) {
    var changes = batteryChanges ?? []
    guard !changes.contains(where: { abs($0.timeIntervalSince(date)) < 86400 }) else { return }
    changes.append(date)
    batteryChanges = changes.sorted()
  }

  /// Drops anything dated after `limit`, such as readings saved while the phone's
  /// clock was wrong, and a half-finished battery count.
  mutating func dropFuture(after limit: Date) {
    history.removeAll { $0.time > limit }
    if latest.time > limit {
      latest =
        history.last
        ?? Sample(
          time: limit.addingTimeInterval(-86400), celsius: latest.celsius,
          humidity: latest.humidity, battery: latest.battery)
    }
    batteryChanges?.removeAll { $0 > limit }
    if let filledThrough, filledThrough > limit { self.filledThrough = nil }
    battery = battery.flatMap {
      $0.since > limit ? nil : BatteryRecord(level: $0.level, since: $0.since)
    }
    // An event ends with its hour, which may not be over yet.
    dismissed?.removeAll { $0.end > limit.addingTimeInterval(3600) }
  }

  public mutating func dismiss(_ events: [RoomEvent]) {
    dismissed = Array(((dismissed ?? []) + events).suffix(100))
  }

  /// Records a fill. When the sensor ignored the full request and only sent a day,
  /// the rest is asked for twice more before giving up on it.
  public mutating func markFilled(at time: Date, shortened: Bool) {
    if shortened, (shortFills ?? 0) < 2 {
      shortFills = (shortFills ?? 0) + 1
    } else {
      shortFills = nil
      filledThrough = time
    }
  }

  public mutating func removeBatteryChange(_ date: Date) {
    batteryChanges?.removeAll { $0 == date }
  }

  public mutating func receive(_ value: Sample) {
    guard value.time >= latest.time else { return }
    latest = value
    hearBattery(value)
    if let last = history.last, value.time.timeIntervalSince(last.time) < 60 { return }
    history.removeAll { value.time.timeIntervalSince($0.time) > 86400 }
    history.append(value)
  }
}

public struct Snapshot: Codable, Sendable {
  public let title: String
  public let reading: Sample
  public let fahrenheit: Bool
  /// Medium or Low once the sensor has settled on it, otherwise nil.
  public let weakBattery: String?
  /// The last day for the chart widgets, in half-hour steps.
  public let trail: [TrendPoint]?
  public static let group = "group.com.justincoleman.Dewpoint"
  public init(room: Room, fahrenheit: Bool) {
    title = room.title
    reading = room.latest
    self.fahrenheit = fahrenheit
    weakBattery = room.weakBattery?.level
    trail = Trend.points(
      room.history, from: room.latest.time.addingTimeInterval(-86400), bucket: 1800, gap: 2700)
  }
}

extension Room {
  /// Fill missing UTC minutes. Phone observations and the live tile always win.
  @discardableResult public mutating func fillGaps(_ readings: [Sample], now: Date) -> Int {
    func minute(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 60)) }
    let cutoff = now.addingTimeInterval(-86400)
    var seen = Set(history.map { minute($0.time) })
    var added = 0
    for sample in readings where sample.time >= cutoff && sample.time <= now {
      if seen.insert(minute(sample.time)).inserted {
        history.append(sample)
        added += 1
      }
    }
    history.removeAll { $0.time < cutoff }
    history.sort { $0.time < $1.time }
    return added
  }
}
