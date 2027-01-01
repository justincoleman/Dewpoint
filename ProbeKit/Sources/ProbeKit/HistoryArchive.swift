import Foundation

/// One hour of readings. Temperatures are whole tenths of °C, as the sensors send them.
public struct HourSummary: Codable, Equatable, Sendable {
  /// Hours since 1970, UTC.
  public let hour: Int
  public private(set) var count = 0
  private var lowTenths = Int.max
  private var highTenths = Int.min
  private var sumTenths = 0
  public private(set) var lowHumidity = Int.max
  public private(set) var highHumidity = Int.min
  private var sumHumidity = 0

  public var time: Date { Date(timeIntervalSince1970: Double(hour) * 3600) }
  public var lowCelsius: Double { Double(lowTenths) / 10 }
  public var highCelsius: Double { Double(highTenths) / 10 }
  public var celsius: Double { Double(sumTenths) / Double(count) / 10 }
  public var humidity: Double { Double(sumHumidity) / Double(count) }

  fileprivate init(hour: Int) { self.hour = hour }

  fileprivate mutating func add(_ sample: Sample) {
    let tenths = Int((sample.celsius * 10).rounded())
    count += 1
    lowTenths = min(lowTenths, tenths)
    highTenths = max(highTenths, tenths)
    sumTenths += tenths
    lowHumidity = min(lowHumidity, sample.humidity)
    highHumidity = max(highHumidity, sample.humidity)
    sumHumidity += sample.humidity
  }

  /// Whether a stored hour could have come from real readings.
  var isPlausible: Bool {
    (1...3600).contains(count) && lowTenths <= highTenths && lowHumidity <= highHumidity
      && lowTenths >= -500 && highTenths <= 1000 && lowHumidity >= 0 && highHumidity <= 100
      && (lowTenths * count...highTenths * count).contains(sumTenths)
      && (lowHumidity * count...highHumidity * count).contains(sumHumidity)
  }

  static func hours(_ samples: [Sample]) -> [HourSummary] {
    var hours = [Int: HourSummary]()
    for sample in samples {
      let hour = Int(floor(sample.time.timeIntervalSince1970 / 3600))
      hours[hour, default: HourSummary(hour: hour)].add(sample)
    }
    return hours.values.sorted { $0.hour < $1.hour }
  }

  /// Short names keep a year of one room under a megabyte.
  private enum CodingKeys: String, CodingKey {
    case hour = "h"
    case count = "n"
    case lowTenths = "tl"
    case highTenths = "th"
    case sumTenths = "ts"
    case lowHumidity = "rl"
    case highHumidity = "rh"
    case sumHumidity = "rs"
  }
}

/// Permanent hourly history, one file per room. Minute readings only last a day.
public struct HistoryArchive: Sendable {
  public private(set) var rooms: [UUID: [HourSummary]] = [:]
  /// Rooms whose file exists but can't be read. Their files are never replaced.
  public private(set) var unreadable = Set<UUID>()
  private var changed = Set<UUID>()
  private let directory: URL

  public init(directory: URL) { self.directory = directory }

  private func file(_ id: UUID) -> URL {
    directory.appending(path: "history-\(id.uuidString).json")
  }

  /// Summarizes readings by hour. Safe to repeat with overlapping readings: an
  /// hour is only replaced by a fuller version of itself, so it survives its
  /// minute readings expiring and still improves when gaps are filled.
  public mutating func add(_ samples: [Sample], to id: UUID) {
    if rooms[id] == nil { load(id) }
    var hours = rooms[id] ?? []
    merge(HourSummary.hours(samples), into: &hours, for: id)
    rooms[id] = hours
  }

  /// Adds hours from a backup by the same rule.
  public mutating func merge(_ summaries: [HourSummary], to id: UUID) {
    if rooms[id] == nil { load(id) }
    var hours = rooms[id] ?? []
    merge(summaries, into: &hours, for: id)
    rooms[id] = hours
  }

  private mutating func merge(
    _ summaries: [HourSummary], into hours: inout [HourSummary], for id: UUID
  ) {
    for summary in summaries {
      let position = hours.lastIndex { $0.hour <= summary.hour }
      if let position, hours[position].hour == summary.hour {
        guard summary.count > hours[position].count else { continue }
        hours[position] = summary
      } else {
        hours.insert(summary, at: position.map { $0 + 1 } ?? 0)
      }
      changed.insert(id)
    }
  }

  /// Forgets a room and deletes its file.
  public mutating func remove(_ id: UUID) throws {
    if FileManager.default.fileExists(atPath: file(id).path) {
      try FileManager.default.removeItem(at: file(id))
    }
    rooms[id] = nil
    changed.remove(id)
    unreadable.remove(id)
  }

  private mutating func load(_ id: UUID) {
    rooms[id] = []
    guard FileManager.default.fileExists(atPath: file(id).path) else { return }
    do {
      rooms[id] = try JSONDecoder().decode([HourSummary].self, from: Data(contentsOf: file(id)))
    } catch { unreadable.insert(id) }
  }

  /// Writes the rooms that changed. Anything that fails is tried again next time.
  public mutating func save() throws {
    for id in changed.subtracting(unreadable) {
      try JSONEncoder().encode(rooms[id] ?? []).write(to: file(id), options: .atomic)
      changed.remove(id)
    }
  }
}

/// The lowest and highest values in one calendar day or week.
public struct RangePoint: Identifiable, Equatable, Sendable {
  public let start: Date
  public fileprivate(set) var lowCelsius: Double
  public fileprivate(set) var highCelsius: Double
  public fileprivate(set) var lowHumidity: Double
  public fileprivate(set) var highHumidity: Double
  public var id: Date { start }
}

extension Trend {
  /// Hourly averages as a line that breaks wherever an hour is missing.
  public static func points(_ hours: [HourSummary], from start: Date) -> [TrendPoint] {
    var points = [TrendPoint]()
    var segment = 0
    var previous: Int?
    for summary in hours where summary.time >= start {
      if let previous, summary.hour != previous + 1 { segment += 1 }
      previous = summary.hour
      points.append(
        TrendPoint(
          time: summary.time.addingTimeInterval(1800), celsius: summary.celsius,
          humidity: summary.humidity, segment: segment))
    }
    return points
  }

  /// Groups time-ordered hours into the calendar's own days or weeks.
  public static func ranges(
    _ hours: [HourSummary], from start: Date, by unit: Calendar.Component, calendar: Calendar
  ) -> [RangePoint] {
    var ranges = [RangePoint]()
    var end = Date.distantPast
    for summary in hours where summary.time >= start {
      if summary.time >= end {
        guard let interval = calendar.dateInterval(of: unit, for: summary.time) else { continue }
        end = interval.end
        ranges.append(
          RangePoint(
            start: interval.start,
            lowCelsius: summary.lowCelsius, highCelsius: summary.highCelsius,
            lowHumidity: Double(summary.lowHumidity), highHumidity: Double(summary.highHumidity)))
      } else {
        let i = ranges.count - 1
        ranges[i].lowCelsius = min(ranges[i].lowCelsius, summary.lowCelsius)
        ranges[i].highCelsius = max(ranges[i].highCelsius, summary.highCelsius)
        ranges[i].lowHumidity = min(ranges[i].lowHumidity, Double(summary.lowHumidity))
        ranges[i].highHumidity = max(ranges[i].highHumidity, Double(summary.highHumidity))
      }
    }
    return ranges
  }
}
