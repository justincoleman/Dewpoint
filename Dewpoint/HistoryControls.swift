import Foundation
import ProbeKit
import SwiftUI

struct HistoryControls: View {
  let monitor: Monitor
  let room: Room
  @State private var mode = HistoryMode.classic
  @State private var confirm = false
  private var sync: HistorySession { monitor.sync }

  var body: some View {
    if HistoryMode(sensorName: room.name) == .seriesS {
      Section {
        Toggle(
          "Fill gaps automatically",
          isOn: Binding(
            get: { monitor.rooms.first { $0.id == room.id }?.autoFill == true },
            set: { monitor.setAutoFill($0, for: room.id) })
        )
        .disabled(monitor.storageError != nil || monitor.previewMode)
      } footer: {
        Text(
          "When you open Dewpoint after a break, it adds what the sensor recorded since the last time, up to 20 days. This sets the sensor’s clock to your phone’s time. Turn it on only for your own sensor."
        )
      }
    }
    Section {
      if sync.busy {
        ProgressView(sync.message)
        Button("Cancel download", role: .cancel) { sync.clear("Download cancelled.") }
      } else if let oldest = sync.preview.first, let newest = sync.preview.last {
        Text(sync.message)
        LabeledContent("From", value: oldest.time.formatted(date: .abbreviated, time: .shortened))
        LabeledContent(
          "Through", value: newest.time.formatted(date: .abbreviated, time: .shortened))
        LabeledContent(
          "Latest in download",
          value: "\(newest.temperature(monitor.fahrenheit)) · \(newest.humidity)%")
        Button("Fill gaps in \(room.title)") { monitor.importPreview() }
          .disabled(monitor.storageError != nil || monitor.previewMode)
        Button("Discard preview", role: .cancel) { sync.clear() }
      } else {
        Picker("Protocol", selection: $mode) {
          ForEach(HistoryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        Button("Download stored history", systemImage: "arrow.down.circle") {
          confirm = true
        }.disabled(monitor.storageError != nil || monitor.previewMode)
        if !sync.message.isEmpty { Text(sync.message).font(.footnote) }
      }
      if !sync.trace.isEmpty {
        DisclosureGroup("Transfer diagnostics") {
          Text(sync.trace).font(.caption.monospaced()).textSelection(.enabled)
          ShareLink(item: sync.trace) {
            Label("Share diagnostics", systemImage: "square.and.arrow.up")
          }
        }
      }
    } header: {
      Text("Experimental")
    } footer: {
      Text(
        "Use S-series for models ending in S, such as TP350S, and Classic for others. S-series sets the sensor clock. S-series asks for up to 20 days, which can take half a minute, and Classic for one day. Keep Dewpoint open. Times are estimated at one-minute intervals. Existing readings take priority."
      )
    }
    .onAppear { mode = HistoryMode(sensorName: room.name) }
    .confirmationDialog(
      "Download from \(room.name) · \(String(room.id.uuidString.prefix(4)))?",
      isPresented: $confirm, titleVisibility: .visible
    ) {
      Button(mode == .classic ? "Request history" : "Set sensor clock and request history") {
        sync.start(room, mode: mode)
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Only connect to your own sensor. These protocols are experimental. Review the preview before importing."
      )
    }
  }
}
