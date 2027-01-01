import Foundation

/// Everything Dewpoint has recorded, in one file that can be restored later.
public struct Backup: Codable, Sendable {
  public struct History: Codable, Sendable {
    public let id: UUID
    public let hours: [HourSummary]
  }
  public let version: Int
  public let rooms: [Room]
  public let history: [History]

  public init(rooms: [Room], archive: HistoryArchive) {
    version = 1
    self.rooms = rooms
    history = rooms.map { History(id: $0.id, hours: archive.rooms[$0.id] ?? []) }
  }

  public enum Problem: Error, LocalizedError {
    case unsupported
    public var errorDescription: String? { "This isn’t a Dewpoint backup this version can read." }
  }

  /// Refuses a file with impossible values, which would be read again at every
  /// launch once saved. Only drops what is dated in the future, since a phone's
  /// clock can be wrong for a while.
  public static func read(_ data: Data, now: Date = .now) throws -> Backup {
    // A later latest reading would make the room ignore live ones until then.
    let limit = now.addingTimeInterval(300)
    guard let backup = try? JSONDecoder().decode(Backup.self, from: data), backup.version == 1,
      backup.history.allSatisfy({
        $0.hours.allSatisfy { $0.isPlausible && (0...10_000_000).contains($0.hour) }
      }),
      backup.rooms.allSatisfy(\.isPlausible)
    else { throw Problem.unsupported }
    return Backup(
      version: 1,
      rooms: backup.rooms.map { room in
        var room = room
        room.dropFuture(after: limit)
        return room
      },
      history: backup.history.map { history in
        History(id: history.id, hours: history.hours.filter { $0.time <= limit })
      })
  }

  private init(version: Int, rooms: [Room], history: [History]) {
    self.version = version
    self.rooms = rooms
    self.history = history
  }

  /// Hourly history as a spreadsheet, in the units the sensors use.
  public static func csv(_ rooms: [Room], _ archive: HistoryArchive) -> String {
    var lines = [
      "room,sensor,hour_utc,readings,humidity_avg,humidity_low,humidity_high,celsius_avg,celsius_low,celsius_high"
    ]
    func number(_ value: Double) -> String {
      String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
    for room in rooms {
      // Quoted, and never able to start a spreadsheet formula.
      let safe =
        "=+-@".contains(room.title.first ?? " ") ? "'" + room.title : room.title
      let name = "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
      for hour in archive.rooms[room.id] ?? [] {
        lines.append(
          [
            name, String(room.id.uuidString.prefix(4)), hour.time.ISO8601Format(),
            String(hour.count), number(hour.humidity), String(hour.lowHumidity),
            String(hour.highHumidity), number(hour.celsius), number(hour.lowCelsius),
            number(hour.highCelsius),
          ].joined(separator: ","))
      }
    }
    return lines.joined(separator: "\n") + "\n"
  }
}

extension Room {
  /// Adds what a backup of the same sensor knows, without losing anything newer.
  public mutating func merge(_ other: Room, now: Date) {
    guard other.id == id else { return }
    if alias.isEmpty { alias = other.alias }
    limits = limits ?? other.limits
    remindAfterDays = remindAfterDays ?? other.remindAfterDays
    autoFill = autoFill ?? other.autoFill
    fillGaps(other.history, now: now)
    for date in other.batteryChanges ?? [] { logBatteryChange(date) }
  }
}

extension Sample {
  fileprivate var isPlausible: Bool {
    (-50...100).contains(celsius) && (0...100).contains(humidity)
      && time.timeIntervalSince1970 >= 0
  }
}

extension Room {
  fileprivate var isPlausible: Bool {
    latest.isPlausible && history.allSatisfy(\.isPlausible)
      && (remindAfterDays.map { (0...365).contains($0) } ?? true)
      && (limits?.isPlausible ?? true)
      && (dismissed ?? []).allSatisfy { (0...10_000_000).contains($0.hours) }
  }
}

extension AlertLimits {
  fileprivate var isPlausible: Bool {
    (0...100).contains(dampAbove) && (0...100).contains(dryBelow)
      && (-50...100).contains(coldBelow)
  }
}
