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

  public static func read(_ data: Data) throws -> Backup {
    guard let backup = try? JSONDecoder().decode(Backup.self, from: data), backup.version == 1,
      backup.history.allSatisfy({ $0.hours.allSatisfy(\.isPlausible) })
    else { throw Problem.unsupported }
    return backup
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
    fillGaps(other.history, now: now)
    for date in other.batteryChanges ?? [] { logBatteryChange(date) }
  }
}
