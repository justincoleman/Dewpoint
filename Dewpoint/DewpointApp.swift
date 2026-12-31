import Charts
import Foundation
import ProbeKit
import SwiftUI

@main
struct DewpointApp: App {
  @State private var monitor = Monitor()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      Dashboard(monitor: monitor)
        .onChange(of: phase, initial: true) { _, phase in
          if phase != .inactive { monitor.setActive(phase == .active) }
        }
        // Auto-Lock can be shorter than a download, and locking cancels it.
        .onChange(of: monitor.sync.busy) { _, busy in
          UIApplication.shared.isIdleTimerDisabled = busy
        }
    }
  }
}

struct Dashboard: View {
  @Bindable var monitor: Monitor
  @State private var alias = ""
  @State private var editing = false
  @State private var humidity = true
  @State private var hours = 24

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        let wide = DashboardLayout.twoColumns(
          availableWidth: Double(proxy.size.width),
          minimumColumn: Double(minimumColumn),
          accessibility: typeSize.isAccessibilitySize
        )
        HStack(spacing: 0) {
          List {
            if let room = monitor.room {
              readings(room)
              if !wide { trends(room) }
            } else {
              ContentUnavailableView(
                "Looking for a sensor", systemImage: "humidity",
                description: Text("Keep your TempPro nearby and close its official app."))
            }
            if !wide || monitor.room == nil { settings }
          }
          .frame(maxWidth: .infinity)
          if wide, let room = monitor.room {
            Divider()
            List {
              trends(room)
              settings
            }.frame(maxWidth: .infinity)
          }
        }
      }
      .navigationTitle("Dewpoint")
      .alert("Room name", isPresented: $editing) {
        TextField("Bedroom", text: $alias)
        Button("Save") { monitor.rename(alias) }
        Button("Cancel", role: .cancel) {}
      }
    }
  }

  @ScaledMetric(relativeTo: .body) private var minimumColumn: CGFloat = 320
  @Environment(\.dynamicTypeSize) private var typeSize

  @ViewBuilder private func readings(_ room: Room) -> some View {
    Section {
      Menu {
        ForEach(monitor.rooms) { sensor in
          Button(sensor.title + " · " + String(sensor.id.uuidString.prefix(4))) {
            if monitor.selected != sensor.id { monitor.sync.clear() }
            monitor.selected = sensor.id
            monitor.save(force: true)
          }
        }
      } label: {
        Label(room.title, systemImage: "chevron.up.chevron.down")
          .font(.headline)
      }
      .buttonStyle(.borderless)
      ReadingView(room: room, fahrenheit: monitor.fahrenheit)
      Button("Rename room") {
        alias = room.alias
        editing = true
      }
    }
    HistoryControls(monitor: monitor, room: room).id(room.id)
  }

  private func trends(_ room: Room) -> some View {
    Section("Recent readings") {
      if typeSize > .large {
        measurement.pickerStyle(.menu)
      } else {
        ViewThatFits(in: .horizontal) {
          measurement.pickerStyle(.segmented)
          measurement.pickerStyle(.menu)
        }
      }
      TimelineView(.periodic(from: .now, by: 60)) { clock in
        Trend(
          room: room, humidity: humidity, fahrenheit: monitor.fahrenheit,
          start: clock.date.addingTimeInterval(-Double(hours * 3600)))
      }
      Picker("Period", selection: $hours) {
        ForEach([1, 6, 24], id: \.self) { Text("\($0)h").tag($0) }
      }.pickerStyle(.segmented)
    }
  }

  private var measurement: some View {
    Picker("Measurement", selection: $humidity) {
      Text("Humidity").tag(true)
      Text("Temperature").tag(false)
    }
  }
  private var settings: some View {
    Section {
      Label(monitor.status, systemImage: "antenna.radiowaves.left.and.right")
      Picker("Temperature", selection: $monitor.fahrenheit) {
        Text("°F").tag(true)
        Text("°C").tag(false)
      }.onChange(of: monitor.fahrenheit) { monitor.save(force: true) }
      if let error = monitor.storageError { Text(error).foregroundStyle(.red) }
      DisclosureGroup("Bluetooth diagnostics") {
        if monitor.diagnostics.isEmpty { Text("No TP3 packets received yet.") }
        ForEach(monitor.diagnostics.keys.sorted(), id: \.self) { key in
          Text(key + "\n" + (monitor.diagnostics[key] ?? ""))
            .font(.caption.monospaced()).textSelection(.enabled)
        }
      }
    } footer: {
      Text("Dewpoint 0.2 listens while open. Widgets show the last saved reading.")
    }
  }
}

struct ReadingView: View {
  let room: Room
  let fahrenheit: Bool
  @ScaledMetric(relativeTo: .largeTitle) private var figure: CGFloat = 76

  var body: some View {
    let s = room.latest
    VStack(alignment: .leading, spacing: 12) {
      Text("Relative humidity").foregroundStyle(.secondary)
      Text("\(s.humidity)%").font(.system(size: figure, weight: .medium, design: .rounded))
        .lineLimit(1).minimumScaleFactor(0.42).monospacedDigit().foregroundStyle(.teal)
      ProgressView(value: Double(s.humidity), total: 100).tint(.teal)
      LabeledContent("Temperature", value: s.temperature(fahrenheit))
      LabeledContent("Dew point", value: s.dewPoint.map { Sample.format($0, fahrenheit) } ?? "—")
      LabeledContent("Battery estimate", value: s.battery)
      TimelineView(.periodic(from: .now, by: 15)) { clock in
        let stale = clock.date.timeIntervalSince(s.time) > 90
        HStack {
          Text(stale ? "Last seen" : "Updated")
          Text(s.time, style: .relative)
          Text("ago")
        }.font(.footnote).foregroundStyle(stale ? Color.orange : Color.secondary)
      }
    }.padding(.vertical, 8)
  }
}

struct Trend: View {
  let room: Room
  let humidity: Bool
  let fahrenheit: Bool
  let start: Date

  var body: some View {
    let samples = room.history.filter { $0.time >= start }
    let values = samples.map {
      humidity ? Double($0.humidity) : (fahrenheit ? $0.celsius * 1.8 + 32 : $0.celsius)
    }
    let unit = humidity ? "%" : (fahrenheit ? "°F" : "°C")
    VStack(alignment: .leading) {
      if let low = values.min(), let high = values.max() {
        Text(String(format: "Low %.1f%@    High %.1f%@", low, unit, high, unit)).font(.caption)
        Chart(samples, id: \.time) { s in
          let y = humidity ? Double(s.humidity) : (fahrenheit ? s.celsius * 1.8 + 32 : s.celsius)
          PointMark(x: .value("Time", s.time), y: .value(unit, y))
            .symbolSize(samples.count > 100 ? 8 : 24)
            .foregroundStyle(humidity ? Color.teal : Color.orange)
        }
        .chartXScale(domain: start...Date())
        .chartYScale(domain: (low - 1)...(high + 1))
        .frame(height: 175)
      } else {
        Text("No samples in this period.")
      }
    }
  }
}
