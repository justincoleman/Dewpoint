import ProbeKit
import SwiftUI

/// What the history adds up to. Uses the dashboard's columns, so it parts at the hinge too.
struct InsightsView: View {
  let monitor: Monitor
  @ScaledMetric(relativeTo: .body) private var minimumColumn: CGFloat = 320
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var phase

  var body: some View {
    GeometryReader { proxy in
      if let room = monitor.room {
        if DashboardLayout.twoColumns(
          availableWidth: Double(proxy.size.width), availableHeight: Double(proxy.size.height),
          minimumColumn: Double(minimumColumn), accessibility: typeSize.isAccessibilitySize)
        {
          SplitColumns {
            ScrollColumn(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 6)) { damp(room) }
          } trailing: {
            ScrollColumn(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 16)) { time(room) }
          }
        } else {
          ScrollColumn {
            damp(room)
            time(room)
          }
        }
      }
    }
    .background {
      Theme.background(monitor.room.map { Comfort(humidity: $0.latest.humidity) } ?? .comfortable)
        .ignoresSafeArea()
    }
    .task(id: phase) {
      // Runs again on returning to Dewpoint, and keeps an open page current.
      while phase == .active, !Task.isCancelled {
        await monitor.weather.refresh()
        try? await Task.sleep(for: .seconds(300))
      }
    }
    .navigationTitle("Insights")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func hours(_ room: Room) -> [HourSummary] { monitor.archive.rooms[room.id] ?? [] }

  @ViewBuilder private func damp(_ room: Room) -> some View {
    let week = Date.now.addingTimeInterval(-7 * 86400)
    let limit = (room.limits ?? AlertLimits()).dampAbove
    DampCard(
      summary: DampSummary(hours(room), from: week, limit: limit, calendar: .current), limit: limit)
    MoldCard(summary: DampSummary(hours(room), from: week, calendar: .current))
    Spacer(minLength: 0)
  }

  @ViewBuilder private func time(_ room: Room) -> some View {
    OutdoorCard(
      room: room.latest, place: monitor.weather.place?.name, air: monitor.weather.air,
      forecast: monitor.weather.forecast, failed: monitor.weather.failed,
      fahrenheit: monitor.fahrenheit
    ) {
      if let attribution = monitor.weather.attribution { WeatherCredit(attribution: attribution) }
    }
    WeeksCard(
      weeks: WeekComparison(hours(room), endingAt: .now), fahrenheit: monitor.fahrenheit)
    TypicalDayCard(
      hours: TypicalHour.day(
        hours(room), from: .now.addingTimeInterval(-30 * 86400), calendar: .current))
    Spacer(minLength: 0)
  }
}
