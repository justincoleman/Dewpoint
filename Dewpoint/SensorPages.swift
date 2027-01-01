import CoreTransferable
import ProbeKit
import SwiftUI
import UniformTypeIdentifiers

struct AlertsPage: View {
  let monitor: Monitor
  let room: Room

  private func bind<Value>(_ path: WritableKeyPath<AlertLimits, Value>) -> Binding<Value> {
    Binding(
      get: { (current.limits ?? AlertLimits())[keyPath: path] },
      set: { value in
        var limits = current.limits ?? AlertLimits()
        limits[keyPath: path] = value
        monitor.update(room.id) { $0.limits = limits }
      })
  }
  private var current: Room { monitor.rooms.first { $0.id == room.id } ?? room }

  var body: some View {
    Form {
      Section {
        Toggle("Show alerts", isOn: bind(\.enabled))
        if (current.limits ?? AlertLimits()).enabled {
          Stepper(value: bind(\.dampAbove), in: 45...85, step: 5) {
            LabeledContent("Too damp above", value: "\(bind(\.dampAbove).wrappedValue)%")
          }
          Stepper(value: bind(\.dryBelow), in: 10...40, step: 5) {
            LabeledContent("Too dry below", value: "\(bind(\.dryBelow).wrappedValue)%")
          }
          Stepper(value: bind(\.coldBelow), in: -5...15, step: 1) {
            LabeledContent(
              "Too cold below",
              value: Sample.format(bind(\.coldBelow).wrappedValue, monitor.fahrenheit))
          }
        }
      } footer: {
        Text(
          "Also covers humidity rising 8% or temperature falling \(monitor.fahrenheit ? "7°F" : "4°C") within an hour. Alerts appear on the dashboard when you open Dewpoint, including for time filled in from the sensor. Dewpoint can’t send them while it’s closed."
        )
      }
    }
    .navigationTitle("Alerts")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct BatteryPage: View {
  let monitor: Monitor
  let room: Room
  @State private var date = Date.now

  private var current: Room { monitor.rooms.first { $0.id == room.id } ?? room }

  var body: some View {
    let changes = current.batteryChanges ?? []
    Form {
      Section {
        LabeledContent("Level", value: current.battery?.level ?? "Unknown")
        if let last = changes.last {
          LabeledContent("This set", value: length(from: last, to: .now))
        }
      }
      Section {
        DatePicker("Replaced on", selection: $date, in: ...Date.now, displayedComponents: .date)
        Button("Log new batteries", systemImage: "plus") {
          monitor.update(room.id) { $0.logBatteryChange(date) }
        }
      } footer: {
        Text("Dewpoint also logs this itself when a low battery reads good again.")
      }
      if !changes.isEmpty {
        Section("Batteries") {
          ForEach(Array(changes.enumerated()).reversed(), id: \.element) { index, start in
            LabeledContent(
              start.formatted(date: .abbreviated, time: .omitted),
              value: index + 1 < changes.count
                ? "Lasted " + length(from: start, to: changes[index + 1]) : "In use")
          }
          .onDelete { offsets in
            let newestFirst = Array(changes.reversed())
            for offset in offsets {
              monitor.update(room.id) { $0.removeBatteryChange(newestFirst[offset]) }
            }
          }
        }
      }
    }
    .navigationTitle("Battery")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func length(from start: Date, to end: Date) -> String {
    let days = Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0
    return days == 1 ? "1 day" : "\(days) days"
  }
}

struct SignalPage: View {
  let monitor: Monitor
  let room: Room

  var body: some View {
    Form {
      Section {
        TimelineView(.periodic(from: .now, by: 1)) { clock in
          SignalMeter(
            strength: monitor.signals[room.id].flatMap {
              clock.date.timeIntervalSince($0.time) < 15 ? $0.strength : nil
            })
        }
      } footer: {
        Text(
          "Stay where you usually use Dewpoint and move the sensor, or leave the sensor and walk around. Wait a few seconds at each spot. Metal, concrete and appliances weaken the signal most."
        )
      }
    }
    .navigationTitle("Signal")
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct BackupFile: Transferable {
  let rooms: [Room]
  let archive: HistoryArchive

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { file in
      try JSONEncoder().encode(Backup(rooms: file.rooms, archive: file.archive))
    }
    .suggestedFileName("Dewpoint backup.json")
  }
}

struct SpreadsheetFile: Transferable {
  let rooms: [Room]
  let archive: HistoryArchive

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .commaSeparatedText) { file in
      Data(Backup.csv(file.rooms, file.archive).utf8)
    }
    .suggestedFileName("Dewpoint history.csv")
  }
}

struct DataPage: View {
  let monitor: Monitor
  @State private var importing = false
  @State private var result: String?

  var body: some View {
    Form {
      Section {
        ShareLink(
          item: BackupFile(rooms: monitor.rooms, archive: monitor.archive),
          preview: SharePreview("Dewpoint backup")
        ) { Label("Save a backup", systemImage: "square.and.arrow.up") }
        Button("Restore a backup", systemImage: "square.and.arrow.down") { importing = true }
          .disabled(monitor.previewMode)
        if let result { Text(result).font(.footnote) }
      } footer: {
        Text(
          "Deleting Dewpoint deletes its history. Save a backup to Files or iCloud Drive first. Restoring adds what’s missing and never removes newer readings."
        )
      }
      Section {
        ShareLink(
          item: SpreadsheetFile(rooms: monitor.rooms, archive: monitor.archive),
          preview: SharePreview("Dewpoint history")
        ) { Label("Export as a spreadsheet", systemImage: "tablecells") }
      } footer: {
        Text("One row per hour and room, as CSV, with temperatures in °C.")
      }
    }
    .navigationTitle("Backup and export")
    .navigationBarTitleDisplayMode(.inline)
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { picked in
      do {
        let url = try picked.get()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let backup = try Backup.read(Data(contentsOf: url))
        try monitor.restore(backup)
        result =
          backup.rooms.count == 1 ? "Restored 1 room." : "Restored \(backup.rooms.count) rooms."
      } catch { result = error.localizedDescription }
    }
  }
}
