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
    VStack(alignment: .leading, spacing: 3) {
      if let s = entry.snapshot {
        HStack(spacing: 4) {
          Text(s.title).lineLimit(1)
          if let level = s.weakBattery {
            Image(systemName: level == "Low" ? "battery.0percent" : "battery.25percent")
              .foregroundStyle(.orange)
              .accessibilityLabel("Battery \(level.lowercased())")
          }
        }
        .font(.caption.bold())
        HStack {
          ReadingLabel(sample: s.reading).foregroundStyle(.teal)
          if family == .accessoryRectangular { Text(s.reading.temperature(s.fahrenheit)) }
        }
        .font(family == .accessoryRectangular ? .subheadline : .title.bold())
        .minimumScaleFactor(0.65).lineLimit(1)
        if family != .accessoryRectangular { Text(s.reading.temperature(s.fahrenheit)) }
        (Text(s.reading.time, style: .relative) + Text(" ago")).font(.caption2)
      } else {
        Label("Open Dewpoint", systemImage: "humidity")
      }
    }.containerBackground(.background, for: .widget)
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
    .supportedFamilies([.systemSmall, .accessoryRectangular])
  }
}
