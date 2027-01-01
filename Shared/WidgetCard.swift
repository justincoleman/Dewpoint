import Charts
import ProbeKit
import SwiftUI

/// The chart widgets, kept here so the app's target can check how they look.
struct ChartWidgetCard: View {
  let snapshot: Snapshot
  /// Adds the temperature chart and dew point.
  let large: Bool

  var body: some View {
    let comfort = Comfort(humidity: snapshot.reading.humidity)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          WidgetTitle(snapshot: snapshot)
          Text("\(snapshot.reading.humidity)%")
            .font(.system(size: 38, weight: .semibold, design: .rounded))
            .monospacedDigit()
          Text(comfort.rawValue).font(.caption.weight(.semibold))
            .foregroundStyle(Theme.zone(comfort))
          Spacer(minLength: 0)
          Text(snapshot.reading.temperature(snapshot.fahrenheit)).font(.subheadline)
          if large, let dew = snapshot.reading.dewPoint {
            Text("Dew point \(Sample.format(dew, snapshot.fahrenheit))")
              .font(.caption).foregroundStyle(.secondary)
          }
          WidgetAge(time: snapshot.reading.time)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: 112, alignment: .leading)
        chart("Humidity", color: Theme.humidity, span: 10) { $0.humidity }
      }
      if large {
        chart("Temperature", color: Theme.temperature, span: snapshot.fahrenheit ? 6 : 4) {
          snapshot.fahrenheit ? $0.celsius * 1.8 + 32 : $0.celsius
        }
      }
    }
  }

  private func chart(
    _ title: String, color: Color, span: Double, value: @escaping (TrendPoint) -> Double
  ) -> some View {
    let points = snapshot.trail ?? []
    let values = points.map(value)
    let scale = Trend.domain(
      low: values.min() ?? 0, high: values.max() ?? 0, minimumSpan: span)
    let end = snapshot.reading.time
    return VStack(alignment: .leading, spacing: 4) {
      Text("\(title), last 24 hours").font(.caption2).foregroundStyle(.secondary)
      if points.count < 2 {
        Text("Open Dewpoint to build a chart.").font(.caption).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        Chart(points) { point in
          LineMark(
            x: .value("Time", point.time), y: .value(title, value(point)),
            series: .value("Segment", point.segment)
          )
          .interpolationMethod(.monotone)
          .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
          .foregroundStyle(color)
        }
        .chartXScale(domain: end.addingTimeInterval(-86400)...end)
        .chartYScale(domain: scale)
        .chartXAxis {
          AxisMarks(values: sixHours(before: end)) {
            AxisGridLine().foregroundStyle(.quaternary)
            AxisValueLabel(format: .dateTime.hour(), collisionResolution: .greedy)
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
    }
  }
}

/// Midnight, 6 AM, noon and 6 PM in the person's own time zone.
private func sixHours(before end: Date) -> [Date] {
  let calendar = Calendar.current
  return [-1, 0].flatMap { day in
    [0, 6, 12, 18].compactMap { hour in
      calendar.date(byAdding: .day, value: day, to: end).flatMap {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0)
      }
    }
  }
  .filter { $0 > end.addingTimeInterval(-86400) && $0 < end }
}

struct WidgetTitle: View {
  let snapshot: Snapshot

  var body: some View {
    HStack(spacing: 4) {
      Text(snapshot.title).lineLimit(1)
      if let level = snapshot.weakBattery {
        Image(systemName: level == "Low" ? "battery.0percent" : "battery.25percent")
          .foregroundStyle(.orange)
          .accessibilityLabel("Battery \(level.lowercased())")
      }
    }
    .font(.caption.bold())
  }
}

struct WidgetAge: View {
  let time: Date
  var body: some View {
    Text("\(Text(time, style: .relative)) ago").font(.caption2).foregroundStyle(.secondary)
  }
}
