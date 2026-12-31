import Charts
import ProbeKit
import SwiftUI

enum Metric {
  case humidity, temperature

  var title: String { self == .humidity ? "Humidity" : "Temperature" }
  var color: Color { self == .humidity ? .teal : .orange }

  func unit(_ fahrenheit: Bool) -> String { self == .humidity ? "%" : (fahrenheit ? "°F" : "°C") }

  func convert(_ celsius: Double, _ fahrenheit: Bool) -> Double {
    fahrenheit ? celsius * 1.8 + 32 : celsius
  }

  func value(_ sample: Sample, _ fahrenheit: Bool) -> Double {
    self == .humidity ? Double(sample.humidity) : convert(sample.celsius, fahrenheit)
  }

  func value(_ point: TrendPoint, _ fahrenheit: Bool) -> Double {
    self == .humidity ? point.humidity : convert(point.celsius, fahrenheit)
  }

  func range(_ point: RangePoint, _ fahrenheit: Bool) -> (low: Double, high: Double) {
    self == .humidity
      ? (point.lowHumidity, point.highHumidity)
      : (convert(point.lowCelsius, fahrenheit), convert(point.highCelsius, fahrenheit))
  }

  func text(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(self == .humidity ? 0 : 1)))
  }
}

/// How far back the charts look. The raw value is the length in hours.
enum Period: Int, CaseIterable {
  case hour = 1
  case sixHours = 6
  case day = 24
  case week = 168
  case month = 720
  case year = 8760

  var label: String {
    switch self {
    case .hour: "1h"
    case .sixHours: "6h"
    case .day: "24h"
    case .week: "7d"
    case .month: "30d"
    case .year: "1y"
    }
  }

  var spokenLabel: String {
    switch self {
    case .hour: "1 hour"
    case .sixHours: "6 hours"
    case .day: "24 hours"
    case .week: "7 days"
    case .month: "30 days"
    case .year: "1 year"
    }
  }

  /// Longer periods use the permanent hourly history instead of minute readings.
  var usesArchive: Bool { rawValue > 24 }

  /// The calendar unit each bar covers, for periods drawn as low-to-high bars.
  var barUnit: Calendar.Component? {
    switch self {
    case .month: .day
    case .year: .weekOfYear
    default: nil
    }
  }

  func start(endingAt end: Date) -> Date {
    let calendar = Calendar.current
    guard let barUnit, let current = calendar.dateInterval(of: barUnit, for: end)?.start else {
      return end.addingTimeInterval(-Double(rawValue) * 3600)
    }
    return calendar.date(byAdding: barUnit, value: self == .month ? -29 : -51, to: current)
      ?? current
  }
}

/// The current value of one measurement above its recent history.
struct MetricCard: View {
  let room: Room
  let archive: [HourSummary]
  let metric: Metric
  let fahrenheit: Bool
  let period: Period
  @ScaledMetric(relativeTo: .largeTitle) private var figure: CGFloat = 46
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let header =
        typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(alignment: .lastTextBaseline))
      header {
        VStack(alignment: .leading, spacing: 0) {
          Text(metric.title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
          HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(metric.text(metric.value(room.latest, fahrenheit)))
              .font(.system(size: figure, weight: .medium, design: .rounded))
              .monospacedDigit()
            Text(metric.unit(fahrenheit))
              .font(.system(size: figure * 0.5, weight: .medium, design: .rounded))
          }
          .foregroundStyle(metric.color)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)
        if !typeSize.isAccessibilitySize { Spacer() }
        TimelineView(.periodic(from: .now, by: 60)) { clock in range(at: clock.date) }
      }
      TimelineView(.periodic(from: .now, by: 60)) { clock in
        TrendChart(
          history: period.usesArchive ? [] : room.history,
          archive: period.usesArchive ? archive : [],
          metric: metric, fahrenheit: fahrenheit, period: period, end: clock.date
        )
        .equatable()
      }
      .frame(minHeight: 112, maxHeight: .infinity)
    }
    .cardStyle()
  }

  @ViewBuilder private func range(at now: Date) -> some View {
    if let (low, high) = extremes(from: period.start(endingAt: now)) {
      Grid(
        alignment: typeSize.isAccessibilitySize ? .leading : .trailing,
        horizontalSpacing: 6, verticalSpacing: 2
      ) {
        GridRow {
          Text("High").foregroundStyle(.secondary)
          Text(metric.text(high) + metric.unit(fahrenheit))
        }
        GridRow {
          Text("Low").foregroundStyle(.secondary)
          Text(metric.text(low) + metric.unit(fahrenheit))
        }
      }
      .font(.subheadline)
      .monospacedDigit()
      .accessibilityElement(children: .combine)
    }
  }

  private func extremes(from start: Date) -> (low: Double, high: Double)? {
    if period.usesArchive {
      let hours = archive.filter { $0.time >= start }
      guard let first = hours.first else { return nil }
      if metric == .humidity {
        return hours.reduce((Double(first.lowHumidity), Double(first.highHumidity))) {
          (min($0.0, Double($1.lowHumidity)), max($0.1, Double($1.highHumidity)))
        }
      }
      let celsius = hours.reduce((first.lowCelsius, first.highCelsius)) {
        (min($0.0, $1.lowCelsius), max($0.1, $1.highCelsius))
      }
      return (metric.convert(celsius.0, fahrenheit), metric.convert(celsius.1, fahrenheit))
    }
    let values = room.history.filter { $0.time >= start }.map { metric.value($0, fahrenheit) }
    guard let low = values.min(), let high = values.max() else { return nil }
    return (low, high)
  }
}

/// Equatable so that a new packet every few seconds doesn't redraw the chart
/// until the saved history or the minute changes.
struct TrendChart: View, Equatable {
  let history: [Sample]
  let archive: [HourSummary]
  let metric: Metric
  let fahrenheit: Bool
  let period: Period
  let end: Date

  var body: some View {
    let start = period.start(endingAt: end)
    Group {
      if let unit = period.barUnit {
        bars(
          Trend.ranges(archive, from: start, by: unit, calendar: .current), unit: unit,
          start: start)
      } else {
        // About 300 points at most, whichever period is showing.
        line(
          period.usesArchive
            ? Trend.points(archive, from: start)
            : Trend.points(history, from: start, bucket: period == .day ? 300 : 60),
          start: start)
      }
    }
    .foregroundStyle(metric.color)
    .chartLegend(.hidden)
    .chartXAxis {
      AxisMarks(values: axisDates(from: start)) {
        AxisGridLine().foregroundStyle(.quaternary)
        AxisValueLabel(format: axisFormat)
      }
    }
    .chartYAxis {
      AxisMarks(values: .automatic(desiredCount: 3)) {
        AxisGridLine().foregroundStyle(.quaternary)
        AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)))
      }
    }
  }

  private func line(_ points: [TrendPoint], start: Date) -> some View {
    let values = points.map { metric.value($0, fahrenheit) }
    let sizes = Dictionary(grouping: points, by: \.segment).mapValues(\.count)
    return Chart(points) { point in
      let y = metric.value(point, fahrenheit)
      if sizes[point.segment] == 1 {
        PointMark(x: .value("Time", point.time), y: .value(metric.title, y))
          .symbolSize(24)
      } else {
        LineMark(
          x: .value("Time", point.time), y: .value(metric.title, y),
          series: .value("Segment", point.segment)
        )
        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
      }
    }
    // The newest reading can be up to a minute later than this clock tick, and
    // an hourly average is drawn at the middle of its hour.
    .chartXScale(domain: start...end.addingTimeInterval(period.usesArchive ? 1800 : 60))
    .chartYScale(domain: domain(low: values.min(), high: values.max()))
    .overlay { if points.count < 2 { emptyNote } }
  }

  /// One bar per day or week, from its lowest to its highest reading.
  private func bars(_ ranges: [RangePoint], unit: Calendar.Component, start: Date) -> some View {
    let values = ranges.map { metric.range($0, fahrenheit) }
    let domain = domain(low: values.map(\.low).min(), high: values.map(\.high).max())
    // Keeps a day with a single value visible.
    let minimum = (domain.upperBound - domain.lowerBound) * 0.015
    let finish = Calendar.current.dateInterval(of: unit, for: end)?.end ?? end
    return Chart(ranges) { point in
      let range = metric.range(point, fahrenheit)
      BarMark(
        x: .value("Date", point.start, unit: unit),
        yStart: .value("Low", range.low - minimum),
        yEnd: .value("High", range.high + minimum),
        width: .ratio(0.65)
      )
      .clipShape(.capsule)
      .accessibilityLabel(point.start.formatted(date: .abbreviated, time: .omitted))
      .accessibilityValue(
        "\(metric.text(range.low)) to \(metric.text(range.high))\(metric.unit(fahrenheit))")
    }
    .chartXScale(domain: start...finish)
    .chartYScale(domain: domain)
    .overlay { if ranges.count < 2 { emptyNote } }
  }

  private var emptyNote: some View {
    Text("History builds while Dewpoint is open.")
      .font(.footnote).foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
  }

  private func domain(low: Double?, high: Double?) -> ClosedRange<Double> {
    Trend.domain(
      low: low ?? 0, high: high ?? 0,
      minimumSpan: metric == .humidity ? 10 : (fahrenheit ? 6 : 4))
  }

  private var axisFormat: Date.FormatStyle {
    switch period {
    case .hour: .dateTime.hour().minute()
    case .sixHours, .day: .dateTime.hour()
    case .week: .dateTime.weekday(.abbreviated)
    case .month: .dateTime.month(.abbreviated).day()
    case .year: .dateTime.month(.abbreviated)
    }
  }

  /// Round dates and times, skipping any whose label would be cut off at the right edge.
  private func axisDates(from start: Date) -> [Date] {
    let calendar = Calendar.current
    let (unit, step): (Calendar.Component, Int) =
      switch period {
      case .hour: (.minute, 15)
      case .sixHours: (.hour, 2)
      case .day: (.hour, 6)
      case .week: (.day, 1)
      case .month: (.day, 7)
      case .year: (.month, 2)
      }
    let first =
      period == .year ? calendar.dateInterval(of: .month, for: start)?.start : nil
    var date = first ?? calendar.startOfDay(for: start)
    var dates = [Date]()
    let last = end.addingTimeInterval(-end.timeIntervalSince(start) * 0.1)
    while date <= last {
      if date >= start { dates.append(date) }
      guard let next = calendar.date(byAdding: unit, value: step, to: date) else { break }
      date = next
    }
    return dates
  }
}

struct DewPointTile: View {
  let room: Room
  let fahrenheit: Bool
  var body: some View {
    Tile(title: "Dew point", symbol: "drop.fill") {
      Text(room.latest.dewPoint.map { Sample.format($0, fahrenheit) } ?? "—")
    }
  }
}

struct SensorTile: View {
  let room: Room
  var body: some View {
    Tile(title: "Battery \(room.latest.battery.lowercased())", symbol: battery) {
      TimelineView(.periodic(from: .now, by: 15)) { clock in
        if clock.date.timeIntervalSince(room.latest.time) > 90 {
          Text(room.latest.time.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
            .foregroundStyle(.orange)
            .accessibilityLabel("Last seen \(room.latest.time.formatted(.relative(presentation: .numeric)))")
        } else {
          Text("Live")
        }
      }
    }
  }

  private var battery: String {
    switch room.latest.battery {
    case "Low": "battery.25percent"
    case "Medium": "battery.50percent"
    case "Good": "battery.100percent"
    default: "sensor.tag.radiowaves.forward"
    }
  }
}

struct Tile<Value: View>: View {
  let title: String
  let symbol: String
  @ViewBuilder let value: Value

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
      value.font(.title2.weight(.medium)).fontDesign(.rounded).monospacedDigit()
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardStyle()
    .accessibilityElement(children: .combine)
  }
}

extension View {
  func cardStyle() -> some View {
    padding(16)
      .background(
        Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
  }
}
