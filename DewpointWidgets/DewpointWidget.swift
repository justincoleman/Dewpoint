import Foundation
import ProbeKit
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
  let date: Date
  let snapshot: Snapshot?
}

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry {
    Entry(date: .now, snapshot: nil)
  }

  private func entry() -> Entry {
    let data = UserDefaults(suiteName: Snapshot.group)?.data(forKey: "snapshot")
    return Entry(
      date: .now, snapshot: data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) })
  }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(entry())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [entry()], policy: .after(Date().addingTimeInterval(1800))))
  }
}

struct Card: View {
  let entry: Entry
  @Environment(\.widgetFamily) var family

  var body: some View {
    Group {
      if let snapshot = entry.snapshot {
        switch family {
        case .systemMedium, .systemLarge:
          ChartWidgetCard(snapshot: snapshot, large: family == .systemLarge)
        default: small(snapshot)
        }
      } else {
        Label("Open Dewpoint", systemImage: "humidity")
      }
    }
    .containerBackground(for: .widget) {
      Theme.background(
        entry.snapshot.map { Comfort(humidity: $0.reading.humidity) } ?? .comfortable)
    }
  }

  private func small(_ snapshot: Snapshot) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      WidgetTitle(snapshot: snapshot)
      HStack {
        ReadingLabel(sample: snapshot.reading).foregroundStyle(Theme.humidity)
        if family == .accessoryRectangular {
          Text(snapshot.reading.temperature(snapshot.fahrenheit))
        }
      }
      .font(family == .accessoryRectangular ? .subheadline : .title.bold())
      .minimumScaleFactor(0.65).lineLimit(1)
      if family != .accessoryRectangular {
        Text(snapshot.reading.temperature(snapshot.fahrenheit))
      }
      WidgetAge(time: snapshot.reading.time)
    }
  }
}

@main
struct DewpointWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Dewpoint", provider: Provider()) { entry in
      Card(entry: entry)
    }
    .configurationDisplayName("Room climate")
    .description("The last saved reading for your selected room.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
  }
}
