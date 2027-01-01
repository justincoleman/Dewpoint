import Foundation

public enum DayPart: String, CaseIterable, Sendable {
  case overnight = "overnight"
  case morning = "in the morning"
  case afternoon = "in the afternoon"
  case evening = "in the evening"

  init(hour: Int) {
    self =
      switch hour {
      case 6..<12: .morning
      case 12..<18: .afternoon
      case 18..<22: .evening
      default: .overnight
      }
  }
}

/// How long a room has been damp, from its hourly averages.
public struct DampSummary: Equatable, Sendable {
  /// Hours with readings. Everything else here is only about these.
  public let recorded: Int
  public let damp: Int
  /// The most damp hours in a row. A missing hour ends the run.
  public let longestRun: Int
  /// When most of the damp hours fell, if they fell mostly at one time of day.
  public let mostly: DayPart?

  /// Nil until there are twelve hours to judge by.
  public init?(_ hours: [HourSummary], from start: Date, limit: Int = 60, calendar: Calendar) {
    let hours = hours.filter { $0.time >= start }
    guard hours.count >= 12 else { return nil }
    recorded = hours.count
    var damp = 0
    var run = 0
    var longest = 0
    var previous: Int?
    var parts = [DayPart: Int]()
    for hour in hours {
      if hour.humidity >= Double(limit) {
        damp += 1
        run = previous == hour.hour - 1 ? run + 1 : 1
        previous = hour.hour
        longest = max(longest, run)
        parts[DayPart(hour: calendar.component(.hour, from: hour.time)), default: 0] += 1
      }
    }
    self.damp = damp
    longestRun = longest
    let most = parts.max { $0.value < $1.value }
    mostly = damp >= 4 && Double(most?.value ?? 0) > Double(damp) * 0.6 ? most?.key : nil
  }

  /// The EPA advises staying below 60% and drying wet materials within 24 to 48
  /// hours. This applies those hours to damp air, as a guide and not a measurement.
  public enum MoldRisk: String, Sendable {
    case low = "Low"
    case watch = "Watch"
    case raised = "Raised"
  }
  public var moldRisk: MoldRisk { longestRun >= 48 ? .raised : (longestRun >= 24 ? .watch : .low) }
}

/// Averages for two periods, each with enough hours to be worth comparing.
public struct WeekComparison: Equatable, Sendable {
  public let humidity: Double
  public let celsius: Double
  public let previousHumidity: Double
  public let previousCelsius: Double

  public init?(_ hours: [HourSummary], endingAt end: Date) {
    func average(_ weeksAgo: Double) -> (Double, Double)? {
      let to = end.addingTimeInterval(-weeksAgo * 7 * 86400)
      let week = hours.filter { $0.time <= to && $0.time > to.addingTimeInterval(-7 * 86400) }
      guard week.count >= 24 else { return nil }
      let count = Double(week.count)
      return (
        week.reduce(0) { $0 + $1.humidity } / count, week.reduce(0) { $0 + $1.celsius } / count
      )
    }
    guard let now = average(0), let before = average(1) else { return nil }
    (humidity, celsius) = now
    (previousHumidity, previousCelsius) = before
  }
}

/// The average reading at one hour of the day.
public struct TypicalHour: Identifiable, Equatable, Sendable {
  public let hour: Int
  public let humidity: Double
  public let celsius: Double
  public var id: Int { hour }

  /// Empty until three different days have been recorded.
  public static func day(_ hours: [HourSummary], from start: Date, calendar: Calendar)
    -> [TypicalHour]
  {
    let hours = hours.filter { $0.time >= start }
    guard Set(hours.map { calendar.startOfDay(for: $0.time) }).count >= 3 else { return [] }
    return Dictionary(grouping: hours) { calendar.component(.hour, from: $0.time) }
      .map { hour, all in
        TypicalHour(
          hour: hour, humidity: all.reduce(0) { $0 + $1.humidity } / Double(all.count),
          celsius: all.reduce(0) { $0 + $1.celsius } / Double(all.count))
      }
      .sorted { $0.hour < $1.hour }
  }
}

/// How far a room has moved in the last few hours.
public struct Change: Equatable, Sendable {
  public let humidity: Int
  public let celsius: Double
  public let dewPoint: Double?
}

extension Room {
  /// Compares the latest reading with the readings around this many hours earlier.
  public func change(hours: Int = 3) -> Change? {
    let then = latest.time.addingTimeInterval(-Double(hours) * 3600)
    let around = history.filter { abs($0.time.timeIntervalSince(then)) <= 600 }
    guard !around.isEmpty else { return nil }
    let count = Double(around.count)
    let humidity = Double(around.reduce(0) { $0 + $1.humidity }) / count
    let dew = around.compactMap(\.dewPoint)
    return Change(
      humidity: Int((Double(latest.humidity) - humidity).rounded()),
      celsius: latest.celsius - around.reduce(0) { $0 + $1.celsius } / count,
      dewPoint: dew.isEmpty
        ? nil : latest.dewPoint.map { $0 - dew.reduce(0, +) / Double(dew.count) })
  }
}
