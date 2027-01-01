import ProbeKit
import SwiftUI

struct SettingsView: View {
  @Bindable var monitor: Monitor
  @State private var confirmingRemoval = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        if let room = monitor.room {
          Section("Room") {
            RoomNameField(monitor: monitor, room: room).id(room.id)
            LabeledContent("Sensor", value: room.name + " · " + room.id.uuidString.prefix(4))
          }
        }
        if let room = monitor.room {
          Section {
            Picker(
              "Remind me",
              selection: Binding(
                get: { room.reminds ? room.remindAfterDays : nil },
                set: { days in Task { await monitor.setReminder(days: days, for: room.id) } })
            ) {
              Text("Off").tag(Int?.none)
              Text("After 1 day").tag(Int?.some(1))
              Text("After 3 days").tag(Int?.some(3))
              Text("After 1 week").tag(Int?.some(7))
            }
            .disabled(monitor.previewMode)
            if room.reminds, let next = monitor.reminders.next[room.id] {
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
              AlertsPage(monitor: monitor, room: room)
            } label: {
              Label("Alerts", systemImage: "bell")
            }
            NavigationLink {
              BatteryPage(monitor: monitor, room: room)
            } label: {
              Label("Battery", systemImage: "battery.75percent")
            }
            NavigationLink {
              SignalPage(monitor: monitor, room: room)
            } label: {
              Label("Signal strength", systemImage: "cellularbars")
            }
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
          Text(
            "Dewpoint records while it’s open. Some sensors can fill in what they recorded meanwhile, under Sensor history. Widgets show the last saved reading."
          )
        }
        Section {
          NavigationLink {
            OutdoorPage(weather: monitor.weather)
          } label: {
            Label("Outdoor weather", systemImage: "cloud.sun")
          }
          NavigationLink {
            DataPage(monitor: monitor)
          } label: {
            Label("Backup and export", systemImage: "externaldrive")
          }
        }
        if monitor.room != nil {
          Section {
            Button("Remove this sensor", role: .destructive) { confirmingRemoval = true }
              .disabled(monitor.previewMode)
          }
        }
        if !monitor.removed.isEmpty {
          Section {
            ForEach(monitor.removed.sorted { $0.value < $1.value }, id: \.key) { id, name in
              LabeledContent(name + " · " + id.prefix(4)) {
                Button("Allow") { monitor.allowAgain(id) }
              }
            }
          } header: {
            Text("Removed sensors")
          } footer: {
            Text("Dewpoint ignores these. Allow one to see it again when it’s nearby.")
          }
        }
      }
      .navigationTitle("Settings")
      .confirmationDialog(
        "Remove \(monitor.room?.title ?? "") and delete its history?",
        isPresented: $confirmingRemoval, titleVisibility: .visible
      ) {
        Button("Remove and delete history", role: .destructive) {
          if let room = monitor.room {
            monitor.remove(room.id)
            dismiss()
          }
        }
      } message: {
        Text("This can’t be undone. Save a backup first if you may want the readings.")
      }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
  }
}

/// Keeps its own room, so that closing Settings after removing a sensor can't give
/// the next room its name.
private struct RoomNameField: View {
  let monitor: Monitor
  let room: Room
  @State private var name: String
  /// The saved name this started from, to tell an edit from an outdated field.
  @State private var saved: String

  init(monitor: Monitor, room: Room) {
    self.monitor = monitor
    self.room = room
    _name = State(initialValue: room.alias)
    _saved = State(initialValue: room.alias)
  }

  var body: some View {
    TextField("Room name", text: $name, prompt: Text(room.name))
      .submitLabel(.done)
      .onSubmit { monitor.rename(room.id, to: name) }
      // Restoring a backup can name the room while this is open.
      .onChange(of: room.alias) {
        name = room.alias
        saved = room.alias
      }
      .onDisappear { if name != saved { monitor.rename(room.id, to: name) } }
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
