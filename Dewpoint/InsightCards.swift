import Charts
import ProbeKit
import SwiftUI

/// A titled card. Shows a note in place of its content until there is enough history.
struct InsightCard<Content: View>: View {
  let title: String
  let symbol: String
  var color = Theme.humidity
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label {
        Text(title).foregroundStyle(.secondary)
      } icon: {
        Image(systemName: symbol).foregroundStyle(color)
      }
      .font(.subheadline.weight(.medium))
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardStyle()
  }
}

private struct Headline: View {
  let text: String
  var body: some View {
    Text(text).font(.system(.title3, design: .rounded, weight: .semibold))
      .fixedSize(horizontal: false, vertical: true)
  }
}

private struct Detail: View {
  let text: String
  var body: some View {
    Text(text).font(.subheadline).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

private func hoursText(_ hours: Int) -> String { hours == 1 ? "1 hour" : "\(hours) hours" }

struct DampCard: View {
  let summary: DampSummary?
  let limit: Int

  var body: some View {
    InsightCard(title: "Damp this week", symbol: "humidity.fill") {
      if let summary {
        if summary.damp == 0 {
          Headline(text: "Never above \(limit)%")
        } else {
          Headline(
            text: "Above \(limit)% for \(hoursText(summary.damp))"
              + (summary.mostly.map { ", mostly \($0.rawValue)" } ?? ""))
          Capsule().fill(.quaternary)
            .overlay(alignment: .leading) {
              GeometryReader { proxy in
                Capsule().fill(Theme.zone(.damp))
                  .frame(width: proxy.size.width * Double(summary.damp) / Double(summary.recorded))
              }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        Detail(text: "Based on \(hoursText(summary.recorded)) recorded of the last 168.")
      } else {
        Detail(text: "Needs 12 hours of history.")
      }
    }
  }
}

struct MoldCard: View {
  let summary: DampSummary?

  private var color: Color {
    switch summary?.moldRisk {
    case .raised: Theme.temperature
    case .watch: Theme.zone(.dry)
    default: Theme.humidity
    }
  }

  var body: some View {
    InsightCard(title: "Mold risk", symbol: "allergens", color: color) {
      if let summary {
        Headline(text: summary.moldRisk.rawValue)
        Detail(
          text: summary.longestRun == 0
            ? "No hours above 60% this week."
            : "Longest stretch above 60% this week: \(hoursText(summary.longestRun)).")
        Text(
          "A guide, not a measurement. The EPA advises staying below 60% and drying damp materials within 24 to 48 hours."
        )
        .font(.footnote).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      } else {
        Detail(text: "Needs 12 hours of history.")
      }
    }
  }
}

struct WeeksCard: View {
  let weeks: WeekComparison?
  let fahrenheit: Bool

  var body: some View {
    InsightCard(title: "This week and last", symbol: "calendar") {
      if let weeks {
        let change = Int(weeks.humidity.rounded()) - Int(weeks.previousHumidity.rounded())
        Headline(
          text: change == 0
            ? "As humid as last week"
            : "\(abs(change))% \(change > 0 ? "more" : "less") humid than last week")
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
          row("This week", weeks.humidity, weeks.celsius)
          row("Last week", weeks.previousHumidity, weeks.previousCelsius)
        }
        .font(.subheadline)
        .monospacedDigit()
      } else {
        Detail(text: "Needs a day of history from each week.")
      }
    }
  }

  private func row(_ title: String, _ humidity: Double, _ celsius: Double) -> some View {
    GridRow {
      Text(title).foregroundStyle(.secondary)
      Text("\(Int(humidity.rounded()))%")
      Text(Sample.format(celsius, fahrenheit))
    }
  }
}

struct TypicalDayCard: View {
  let hours: [TypicalHour]

  var body: some View {
    InsightCard(title: "Typical day", symbol: "clock") {
      if let high = hours.max(by: { $0.humidity < $1.humidity }),
        let low = hours.min(by: { $0.humidity < $1.humidity })
      {
        Headline(
          text: high.humidity - low.humidity < 2
            ? "Steady all day, around \(Int(high.humidity.rounded()))%"
            : "Most humid around \(label(high.hour)), least around \(label(low.hour))")
        Chart(hours) { hour in
          LineMark(x: .value("Hour", hour.hour), y: .value("Humidity", hour.humidity))
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)
            .foregroundStyle(Theme.humidity)
            .accessibilityLabel(label(hour.hour))
            .accessibilityValue("\(Int(hour.humidity.rounded())) percent")
        }
        .chartXScale(domain: 0...23)
        .chartYScale(
          domain: Trend.domain(low: low.humidity, high: high.humidity, minimumSpan: 10)
        )
        .chartXAxis {
          AxisMarks(values: [0, 6, 12, 18]) { value in
            AxisGridLine().foregroundStyle(.quaternary)
            AxisValueLabel { if let hour = value.as(Int.self) { Text(label(hour)) } }
          }
        }
        .chartYAxis {
          AxisMarks(values: .automatic(desiredCount: 3)) {
            AxisGridLine().foregroundStyle(.quaternary)
            AxisValueLabel()
          }
        }
        .frame(height: 120)
        Detail(text: "Average humidity by time of day over the last 30 days.")
      } else {
        Detail(text: "Needs readings from three different days.")
      }
    }
  }

  private func label(_ hour: Int) -> String {
    (Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now)
      .formatted(.dateTime.hour())
  }
}

/// What happened since the person last looked.
struct EventsNotice: View {
  let events: [RoomEvent]
  let limits: AlertLimits
  let fahrenheit: Bool
  let dismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Since you last checked").font(.headline)
        Spacer()
        Button("Dismiss", systemImage: "xmark", action: dismiss)
          .labelStyle(.iconOnly)
          .foregroundStyle(.secondary)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(.rect)
          .padding(-12)
      }
      ForEach(events.suffix(3).reversed()) { event in
        Label {
          VStack(alignment: .leading, spacing: 2) {
            Text(title(event)).font(.subheadline.weight(.medium))
            Text(event.start.formatted(.dateTime.weekday(.wide).hour()) + (advice(event) ?? ""))
              .font(.footnote).foregroundStyle(.secondary)
          }
          .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: symbol(event)).foregroundStyle(Theme.temperature)
        }
        .accessibilityElement(children: .combine)
      }
      if events.count > 3 { Detail(text: "And \(events.count - 3) more.") }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardStyle()
  }

  private func title(_ event: RoomEvent) -> String {
    let time = hoursText(event.hours)
    let value = Int(event.extreme.rounded())
    switch event.kind {
    case .damp: return "Above \(limits.dampAbove)% for \(time), up to \(value)%"
    case .dry: return "Below \(limits.dryBelow)% for \(time), down to \(value)%"
    case .cold:
      return
        "Below \(Sample.format(limits.coldBelow, fahrenheit)) for \(time), down to \(Sample.format(event.extreme, fahrenheit))"
    case .jump: return "Humidity rose \(value)% within an hour"
    case .drop:
      let fall = event.extreme * (fahrenheit ? 1.8 : 1)
      return "Temperature fell \(Int(fall.rounded()))° within an hour"
    }
  }

  private func advice(_ event: RoomEvent) -> String? {
    switch event.kind {
    case .jump: ". Check for a leak or a stopped dehumidifier."
    case .cold: ". Pipes can freeze at \(Sample.format(0, fahrenheit))."
    default: nil
    }
  }

  private func symbol(_ event: RoomEvent) -> String {
    switch event.kind {
    case .damp: "humidity.fill"
    case .dry: "sun.max.fill"
    case .cold: "snowflake"
    case .jump: "arrow.up.right"
    case .drop: "thermometer.low"
    }
  }
}

/// Live strength while walking around with the sensor.
struct SignalMeter: View {
  /// Smoothed, in dBm. Nil when nothing was heard in the last few seconds.
  let strength: Double?

  private var bars: Int {
    guard let strength else { return 0 }
    return strength >= -60 ? 4 : (strength >= -72 ? 3 : (strength >= -85 ? 2 : 1))
  }

  var body: some View {
    VStack(spacing: 14) {
      HStack(alignment: .bottom, spacing: 10) {
        ForEach(1...4, id: \.self) { bar in
          RoundedRectangle(cornerRadius: 6)
            .fill(bar <= bars ? Theme.humidity : Color.secondary.opacity(0.2))
            .frame(width: 26, height: CGFloat(bar) * 24)
        }
      }
      Text(["No signal", "Very weak", "Weak", "Good", "Strong"][bars])
        .font(.system(.title2, design: .rounded, weight: .semibold))
      Text(strength.map { "\(Int($0.rounded())) dBm" } ?? "Waiting for the sensor…")
        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical)
    .accessibilityElement(children: .combine)
  }
}

/// Whether opening a window would help.
struct OutdoorCard<Credit: View>: View {
  let room: Sample
  let place: String?
  let air: OutdoorAir?
  let forecast: [OutdoorAir]
  let failed: Bool
  let fahrenheit: Bool
  @ViewBuilder let credit: Credit

  var body: some View {
    InsightCard(title: place.map { "Outside in \($0)" } ?? "Outside", symbol: "window.casement") {
      if let air, let airing = Airing(room: room, outdoor: air), let inside = room.dewPoint {
        Headline(text: headline(airing))
        Detail(
          text:
            "Dew point \(Sample.format(air.dewPoint, fahrenheit)) outside, \(Sample.format(inside, fahrenheit)) in this room. Lower is drier."
        )
        if let best = Airing.bestTime(room: room, now: air, forecast: forecast) {
          Detail(
            text:
              "Driest around \(best.time.formatted(.dateTime.weekday(.abbreviated).hour())), at \(Sample.format(best.dewPoint, fahrenheit))."
          )
        }
        if airing == .drier, air.celsius < 5 {
          Detail(text: "It’s \(Sample.format(air.celsius, fahrenheit)) out, so keep it short.")
        }
        credit
      } else if place == nil {
        Detail(text: "Choose your town in Settings to see whether airing out would help.")
      } else {
        Detail(text: failed ? "Couldn’t get the weather. Try again later." : "Getting the weather…")
      }
    }
  }

  private func headline(_ airing: Airing) -> String {
    switch airing {
    case .drier: "Airing out would dry this room"
    case .same: "Airing out won’t change much"
    case .damper: "Keep it closed: outside is damper"
    case .condensation: "Keep it closed: outside air would leave condensation"
    }
  }
}
