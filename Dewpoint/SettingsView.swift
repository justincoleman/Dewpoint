import ProbeKit
import SwiftUI

struct SettingsView: View {
  @Bindable var monitor: Monitor
  @State private var name = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        if let room = monitor.room {
          Section("Room") {
            TextField("Room name", text: $name, prompt: Text(room.name))
              .submitLabel(.done)
              .onAppear { name = room.alias }
              .onSubmit { monitor.rename(name) }
              .onDisappear { monitor.rename(name) }
            LabeledContent("Sensor", value: room.name + " · " + room.id.uuidString.prefix(4))
          }
        }
        if let room = monitor.room {
          Section {
            Picker(
              "Remind me",
              selection: Binding(
                get: { room.remindAfterDays },
                set: { days in Task { await monitor.setReminder(days: days, for: room.id) } })
            ) {
              Text("Off").tag(Int?.none)
              Text("After 1 day").tag(Int?.some(1))
              Text("After 3 days").tag(Int?.some(3))
              Text("After 1 week").tag(Int?.some(7))
            }
            .disabled(monitor.previewMode)
            if room.remindAfterDays != nil, let next = monitor.reminders.next[room.id] {
              LabeledContent(
                "If nothing is heard", value: next.formatted(date: .abbreviated, time: .shortened))
            }
            if monitor.reminders.denied {
              Text("Allow notifications for Dewpoint in the Settings app.")
                .foregroundStyle(.orange)
            }
          } header: {
            Text("Battery reminders")
          } footer: {
            Text(
              "Dewpoint can only check the battery while it’s open near the sensor. You get a reminder when it hasn’t heard the sensor for this long, and every evening once the battery is low."
            )
          }
          .task(id: room.id) { await monitor.reminders.refresh(room) }
        }
        Section {
          Picker("Temperature", selection: $monitor.fahrenheit) {
            Text("°F").tag(true)
            Text("°C").tag(false)
          }
          .onChange(of: monitor.fahrenheit) { monitor.save(force: true) }
        }
        Section {
          if let room = monitor.room {
            NavigationLink {
              List { HistoryControls(monitor: monitor, room: room) }
                .navigationTitle("Sensor history")
                .navigationBarTitleDisplayMode(.inline)
            } label: {
              Label("Sensor history", systemImage: "clock.arrow.circlepath")
            }
          }
          NavigationLink {
            DiagnosticsView(monitor: monitor)
          } label: {
            Label("Bluetooth diagnostics", systemImage: "antenna.radiowaves.left.and.right")
          }
        } footer: {
          Text("Dewpoint records while it’s open. Some sensors can fill in what they recorded meanwhile, under Sensor history. Widgets show the last saved reading.")
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
  }
}

struct DiagnosticsView: View {
  let monitor: Monitor

  var body: some View {
    List {
      Section { LabeledContent("Status", value: monitor.status) }
      Section("Latest packets") {
        if monitor.diagnostics.isEmpty { Text("No TP3 packets received yet.") }
        ForEach(monitor.diagnostics.keys.sorted(), id: \.self) { key in
          VStack(alignment: .leading, spacing: 4) {
            Text(key)
            Text(monitor.diagnostics[key] ?? "").font(.caption.monospaced())
              .foregroundStyle(.secondary)
          }
          .textSelection(.enabled)
        }
      }
    }
    .navigationTitle("Bluetooth diagnostics")
    .navigationBarTitleDisplayMode(.inline)
  }
}
