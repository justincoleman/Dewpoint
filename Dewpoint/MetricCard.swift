import Charts
import ProbeKit
import SwiftUI

enum Metric {
  case humidity, temperature

  var title: String { self == .humidity ? "Humidity" : "Temperature" }
  var color: Color { self == .humidity ? Theme.humidity : Theme.temperature }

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

/// The history of one measurement, with its highest and lowest values.
struct MetricCard: View {
  let room: Room
  let archive: [HourSummary]
  let metric: Metric
  let fahrenheit: Bool
  let period: Period
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      let header =
        typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
      header {
        Text(metric.title).font(.headline)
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
      HStack(spacing: 10) {
        Text("Low \(Text(metric.text(low) + metric.unit(fahrenheit)).foregroundStyle(.primary))")
        Text("High \(Text(metric.text(high) + metric.unit(fahrenheit)).foregroundStyle(.primary))")
      }
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.7)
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
  /// Where a finger is resting on the chart.
  @State var touched: Date?

  static func == (a: Self, b: Self) -> Bool {
    a.history == b.history && a.archive == b.archive && a.metric == b.metric
      && a.fahrenheit == b.fahrenheit && a.period == b.period && a.end == b.end
  }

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
    .chartXSelection(value: $touched)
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
        AxisValueLabel(
          format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)))
      }
    }
  }

  private func line(_ points: [TrendPoint], start: Date) -> some View {
    let values = points.map { metric.value($0, fahrenheit) }
    let segments = Dictionary(grouping: points, by: \.segment)
    // Shading under a short run of readings would look like a bar.
    let shaded = Set(
      segments.filter { _, run in
        run[run.count - 1].time.timeIntervalSince(run[0].time) >= end.timeIntervalSince(start) / 4
      }.keys)
    let scale = domain(low: values.min(), high: values.max())
    let reach = end.timeIntervalSince(start) / 24
    return Chart {
      ForEach(points) { point in
        let y = metric.value(point, fahrenheit)
        if segments[point.segment]?.count == 1 {
          PointMark(x: .value("Time", point.time), y: .value(metric.title, y))
            .symbolSize(24)
        } else {
          if shaded.contains(point.segment) {
            AreaMark(
              x: .value("Time", point.time), yStart: .value("Base", scale.lowerBound),
              yEnd: .value(metric.title, y), series: .value("Segment", point.segment)
            )
            .foregroundStyle(
              LinearGradient(
                colors: [metric.color.opacity(0.28), metric.color.opacity(0)],
                startPoint: .top, endPoint: .bottom))
          }
          LineMark(
            x: .value("Time", point.time), y: .value(metric.title, y),
            series: .value("Segment", point.segment)
          )
          .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
      }
      if let touched, let point = Trend.nearest(points, to: touched, within: reach) {
        PointMark(
          x: .value("Time", point.time), y: .value(metric.title, metric.value(point, fahrenheit)))
        marker(
          at: point.time,
          time: point.time.formatted(
            period.usesArchive
              ? .dateTime.weekday(.abbreviated).hour() : .dateTime.hour().minute()),
          value: metric.text(metric.value(point, fahrenheit)) + metric.unit(fahrenheit))
      }
    }
    // The newest reading can be up to a minute later than this clock tick, and
    // an hourly average is drawn at the middle of its hour.
    .chartXScale(domain: start...end.addingTimeInterval(period.usesArchive ? 1800 : 60))
    .chartYScale(domain: scale)
    .overlay { if points.count < 2 { emptyNote } }
  }

  /// One bar per day or week, from its lowest to its highest reading.
  private func bars(_ ranges: [RangePoint], unit: Calendar.Component, start: Date) -> some View {
    let values = ranges.map { metric.range($0, fahrenheit) }
    let domain = domain(low: values.map(\.low).min(), high: values.map(\.high).max())
    // Keeps a day with a single value visible.
    let minimum = (domain.upperBound - domain.lowerBound) * 0.015
    let finish = Calendar.current.dateInterval(of: unit, for: end)?.end ?? end
    return Chart {
      ForEach(ranges) { point in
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
      if let touched, let point = ranges.last(where: { $0.start <= touched }),
        let span = Calendar.current.dateInterval(of: unit, for: point.start), touched < span.end
      {
        let range = metric.range(point, fahrenheit)
        marker(
          at: span.start.addingTimeInterval(span.duration / 2),
          time: (unit == .day ? "" : "Week of ")
            + point.start.formatted(.dateTime.month(.abbreviated).day()),
          value: "\(metric.text(range.low)) to \(metric.text(range.high))\(metric.unit(fahrenheit))"
        )
      }
    }
    .chartXScale(domain: start...finish)
    .chartYScale(domain: domain)
    .overlay { if ranges.count < 2 { emptyNote } }
  }

  /// A line under the finger, with the exact value.
  private func marker(at date: Date, time: String, value: String) -> some ChartContent {
    RuleMark(x: .value("Time", date))
      .lineStyle(StrokeStyle(lineWidth: 1.5))
      .foregroundStyle(Color.primary.opacity(0.7))
      .annotation(
        position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
      ) {
        VStack(spacing: 0) {
          Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
          Text(time).font(.caption2).foregroundStyle(Color.secondary)
        }
        .monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
      }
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

/// Shown until the sensor reports a good battery again.
struct BatteryNotice: View {
  let battery: BatteryRecord

  var body: some View {
    let low = battery.level == "Low"
    Label {
      VStack(alignment: .leading, spacing: 2) {
        Text(low ? "Replace the sensor’s batteries" : "Sensor battery getting low")
          .font(.headline)
        Text(
          "\(low ? "Low" : "Half or less") since \(battery.since.formatted(date: .abbreviated, time: .omitted))"
        )
        .font(.subheadline).foregroundStyle(.secondary)
      }
    } icon: {
      Image(systemName: low ? "battery.0percent" : "battery.25percent")
        .foregroundStyle(Theme.temperature)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardStyle()
    .accessibilityElement(children: .combine)
  }
}

/// Whether readings are arriving, and the sensor's battery.
struct SignalRow: View {
  let sample: Sample
  let isLive: Bool
  var isFilling = false

  var body: some View {
    HStack(spacing: 18) {
      if isFilling {
        Label("Filling gaps", systemImage: "arrow.down.circle")
      } else if isLive {
        Label("Live", systemImage: "dot.radiowaves.left.and.right")
      } else {
        Label(
          sample.time.formatted(.relative(presentation: .numeric)),
          systemImage: "dot.radiowaves.left.and.right"
        )
        .foregroundStyle(Theme.temperature)
      }
      Label("Battery \(sample.battery.lowercased())", systemImage: battery)
        .foregroundStyle(
          BatteryRecord.isWeak(sample.battery)
            ? AnyShapeStyle(Theme.temperature) : AnyShapeStyle(.secondary))
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .minimumScaleFactor(0.7)
  }

  private var battery: String {
    switch sample.battery {
    case "Low": "battery.25percent"
    case "Medium": "battery.50percent"
    default: "battery.100percent"
    }
  }
}

private struct TightLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 2) {
      configuration.icon
      configuration.title
    }
  }
}

struct Tile: View {
  let title: String
  let symbol: String
  let color: Color
  let value: String
  /// Degrees since three hours ago, in the unit shown.
  var change: Double?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Label {
        Text(title).foregroundStyle(.secondary)
      } icon: {
        Image(systemName: symbol).foregroundStyle(color)
      }
      .font(.subheadline.weight(.medium))
      HStack(alignment: .firstTextBaseline) {
        Text(value)
          .font(.system(.title, design: .rounded, weight: .semibold))
          .contentTransition(.numericText())
        if let change, abs(change) >= 0.5 {
          Spacer(minLength: 4)
          Label(
            change.magnitude.formatted(.number.precision(.fractionLength(1))) + "°",
            systemImage: change > 0 ? "arrow.up.right" : "arrow.down.right"
          )
          .labelStyle(TightLabel())
          .font(.footnote.weight(.medium))
          .foregroundStyle(.secondary)
          .accessibilityLabel(
            "\(change > 0 ? "Up" : "Down") \(change.magnitude.formatted(.number.precision(.fractionLength(1)))) degrees in 3 hours"
          )
        }
      }
      .monospacedDigit()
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
      .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
  }
}
