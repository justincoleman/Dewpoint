import ProbeKit
import SwiftUI
import UIKit

/// Every Bluetooth device in range, with its raw data. This is how to find a thermometer that
/// the app doesn't recognize by itself.
struct NearbyDevicesView: View {
    @Environment(CookModel.self) private var model

    var body: some View {
        List {
            Section {
                ForEach(likely) { DeviceLink(device: $0) }
                if likely.isEmpty {
                    Text("None yet. Take the probe out of the booster and move closer.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Looks like a TempSpike")
            }
            Section {
                ForEach(others) { DeviceLink(device: $0) }
            } header: {
                Text("Everything else")
            } footer: {
                Text("Strongest signal first. If yours is here, hold the iPhone against the booster and it should move to the top.")
            }
        }
        .navigationTitle("Nearby Devices")
        .onAppear { model.startBrowsing() }
        .onDisappear { model.stopBrowsing() }
    }

    private var likely: [NearbyDevice] { model.nearbyDevices.filter(\.isLikelyProbe) }
    private var others: [NearbyDevice] { model.nearbyDevices.filter { !$0.isLikelyProbe } }
}

private struct DeviceLink: View {
    @Environment(CookModel.self) private var model
    @State private var isShowingDetails = false
    let device: NearbyDevice

    var body: some View {
        Button {
            isShowingDetails = true
        } label: {
            LabeledContent {
                Text("\(device.latest.rssi) dBm").monospacedDigit()
            } label: {
                Text(device.name ?? "Unnamed")
                if let summary = device.summary(in: model.unit) { Text(summary) }
            }
        }
        .tint(.primary)
        .sheet(isPresented: $isShowingDetails) { DeviceDetails(device: device) }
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
                    LabeledContent("Signal", value: "\(device.latest.rssi) dBm")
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

    fileprivate var serviceText: String {
        serviceUUIDs.isEmpty ? "None" : serviceUUIDs.joined(separator: "\n")
    }

    fileprivate var recordText: String {
        manufacturerRecord.map { "\($0.hexString)\n(\($0.count) bytes)" } ?? "None"
    }

    fileprivate var report: String {
        """
        Name: \(name ?? "none")
        Signal: \(latest.rssi) dBm
        Services: \(serviceUUIDs.isEmpty ? "none" : serviceUUIDs.joined(separator: ", "))
        Manufacturer data: \(manufacturerRecord?.hexString ?? "none")
        """
    }
}
