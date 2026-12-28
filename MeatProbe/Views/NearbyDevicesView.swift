import ProbeKit
import SwiftUI
import UIKit

/// Every Bluetooth device in range, with its raw data. This is how to find a thermometer that
/// the app doesn't recognize by itself.
struct NearbyDevicesView: View {
    @Environment(CookModel.self) private var model
    @State private var searchText = ""
    /// Held here rather than in a row, so a refresh of the list can't close the sheet.
    @State private var selected: NearbyDevice?

    var body: some View {
        List {
            Section {
                ForEach(likely) { row(for: $0) }
                if likely.isEmpty {
                    Text("None yet. Take the probe out of the booster and move closer.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Looks like a TempSpike")
            }
            Section {
                ForEach(named) { row(for: $0) }
            } header: {
                Text("Other named devices")
            }
            Section {
                ForEach(unnamed) { row(for: $0) }
            } header: {
                Text("Unnamed devices")
            } footer: {
                Text("Hold the iPhone against the booster. Its signal should be the one closest to zero.")
            }
        }
        .searchable(text: $searchText, prompt: "Device name")
        .autocorrectionDisabled()
        .navigationTitle("Nearby Devices")
        .onAppear { model.startBrowsing() }
        .onDisappear { model.stopBrowsing() }
        .sheet(item: $selected) { device in
            DeviceDetails(device: model.nearbyDevices.first { $0.id == device.id } ?? device)
        }
    }

    private func row(for device: NearbyDevice) -> some View {
        DeviceRow(device: device) { selected = device }
    }

    private var matches: [NearbyDevice] {
        guard !searchText.isEmpty else { return model.nearbyDevices }
        return model.nearbyDevices.filter { $0.name?.localizedCaseInsensitiveContains(searchText) == true }
    }

    private var likely: [NearbyDevice] { matches.filter(\.isLikelyProbe) }
    private var named: [NearbyDevice] { matches.filter { !$0.isLikelyProbe && $0.name != nil } }
    private var unnamed: [NearbyDevice] { matches.filter { !$0.isLikelyProbe && $0.name == nil } }
}

private struct DeviceRow: View {
    @Environment(CookModel.self) private var model
    let device: NearbyDevice
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LabeledContent {
                Text(device.signalText).monospacedDigit()
            } label: {
                Text(device.name ?? "Unnamed")
                if let summary = device.summary(in: model.unit) { Text(summary) }
            }
        }
        .tint(.primary)
    }
}

private struct DeviceDetails: View {
    @Environment(CookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let device: NearbyDevice

    var body: some View {
        NavigationStack {
            Form {
                Section("Read as a TempSpike") {
                    if let broadcast = device.broadcast {
                        LabeledContent("Meat", value: model.unit.long(broadcast.meatCelsius))
                        LabeledContent("Ambient", value: model.unit.long(broadcast.ambientCelsius))
                        LabeledContent("Battery", value: "\(Int(broadcast.batteryPercent.rounded()))%")
                        LabeledContent("Probe number", value: "\(broadcast.probeNumber)")
                    } else {
                        Text("This data isn't in a format the app knows.")
                    }
                }
                Section("Broadcast") {
                    LabeledContent("Signal", value: device.signalText)
                    LabeledContent("Services", value: device.serviceText)
                    LabeledContent("Manufacturer data", value: device.recordText)
                }
                .monospaced()
                Section {
                    Button("Use This Device") {
                        model.use(device)
                        dismiss()
                    }
                    .disabled(device.broadcast?.isPlausible != true)
                    Button("Copy Details") { UIPasteboard.general.string = device.report }
                }
            }
            .navigationTitle(device.name ?? "Unnamed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}

extension NearbyDevice {
    fileprivate func summary(in unit: TemperatureUnit) -> String? {
        guard let broadcast, broadcast.isPlausible else { return nil }
        return "Meat \(unit.long(broadcast.meatCelsius)), ambient \(unit.long(broadcast.ambientCelsius))"
    }

    fileprivate var signalText: String {
        latest.isLinked ? "Connected" : "\(latest.rssi) dBm"
    }

    fileprivate var serviceText: String {
        serviceUUIDs.isEmpty ? "None" : serviceUUIDs.joined(separator: "\n")
    }

    fileprivate var recordText: String {
        manufacturerRecord.map { "\($0.hexString)\n(\($0.count) bytes)" } ?? "None"
    }

    fileprivate var report: String {
        """
        Name: \(name ?? "none")
        Signal: \(signalText)
        Services: \(serviceUUIDs.isEmpty ? "none" : serviceUUIDs.joined(separator: ", "))
        Manufacturer data: \(manufacturerRecord?.hexString ?? "none")
        """
    }
}
