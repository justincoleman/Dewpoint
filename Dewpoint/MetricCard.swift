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

  func text(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(self == .humidity ? 0 : 1)))
  }
}

/// The current value of one measurement above its recent history.
struct MetricCard: View {
  let room: Room
  let metric: Metric
  let fahrenheit: Bool
  let hours: Int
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
          history: room.history, metric: metric, fahrenheit: fahrenheit, hours: hours,
          end: clock.date
        )
        .equatable()
      }
      .frame(minHeight: 112, maxHeight: .infinity)
    }
    .cardStyle()
  }

  @ViewBuilder private func range(at now: Date) -> some View {
    let start = now.addingTimeInterval(-Double(hours) * 3600)
    let values = room.history.filter { $0.time >= start }.map { metric.value($0, fahrenheit) }
    if let low = values.min(), let high = values.max() {
      Grid(
        alignment: typeSize.isAccessibilitySize ? .leading : .trailing, horizontalSpacing: 6, verticalSpacing: 2) {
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
}

/// Equatable so that a new packet every few seconds doesn't redraw the chart
/// until the saved history or the minute changes.
struct TrendChart: View, Equatable {
  let history: [Sample]
  let metric: Metric
  let fahrenheit: Bool
  let hours: Int
  let end: Date

  var body: some View {
    let start = end.addingTimeInterval(-Double(hours) * 3600)
    // About 300 points at most, whichever period is showing.
    let points = Trend.points(history, from: start, bucket: hours > 6 ? 300 : 60)
    let values = points.map { metric.value($0, fahrenheit) }
    let sizes = Dictionary(grouping: points, by: \.segment).mapValues(\.count)
    let domain = Trend.domain(
      low: values.min() ?? 0, high: values.max() ?? 0,
      minimumSpan: metric == .humidity ? 10 : (fahrenheit ? 6 : 4))
    Chart(points) { point in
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
    .foregroundStyle(metric.color)
    .chartLegend(.hidden)
    // The newest reading can be up to a minute later than this clock tick.
    .chartXScale(domain: start...end.addingTimeInterval(60))
    .chartYScale(domain: domain)
    .chartXAxis {
      AxisMarks(values: axisDates(from: start)) {
        AxisGridLine().foregroundStyle(.quaternary)
        if hours == 1 {
          AxisValueLabel(format: .dateTime.hour().minute())
        } else {
          AxisValueLabel(format: .dateTime.hour())
        }
      }
    }
    .chartYAxis {
      AxisMarks(values: .automatic(desiredCount: 3)) {
        AxisGridLine().foregroundStyle(.quaternary)
        AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)))
      }
    }
    .overlay {
      if points.count < 2 {
        Text("History builds while Dewpoint is open.")
          .font(.footnote).foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
  }

  /// Round clock times, skipping any whose label would be cut off at the right edge.
  private func axisDates(from start: Date) -> [Date] {
    let calendar = Calendar.current
    let minutes = hours == 1 ? 15 : (hours == 6 ? 120 : 360)
    var date = calendar.startOfDay(for: start)
    var dates = [Date]()
    let last = end.addingTimeInterval(-Double(hours) * 3600 * 0.1)
    while date <= last {
      if date >= start { dates.append(date) }
      guard let next = calendar.date(byAdding: .minute, value: minutes, to: date) else { break }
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
