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
          Text("Dewpoint records while it’s open. Some sensors can fill in the last 24 hours, under Sensor history. Widgets show the last saved reading.")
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
