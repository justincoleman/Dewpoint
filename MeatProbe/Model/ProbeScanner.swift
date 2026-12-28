import CoreBluetooth
import Foundation
import ProbeKit

/// One advertisement, copied out of Core Bluetooth's types.
struct Advertisement {
    let deviceID: UUID
    let name: String?
    let rssi: Int
    let serviceUUIDs: [String]
    let manufacturerRecord: [UInt8]?
    let date: Date

    var broadcast: ProbeBroadcast? {
        manufacturerRecord.flatMap(ProbeBroadcast.init(manufacturerRecord:))
    }

    var isLikelyProbe: Bool {
        ProbeBroadcast.isLikelyProbe(name: name, serviceUUIDs: serviceUUIDs)
    }
}

/// Listens for advertisements. The app never connects to the probe, so it needs no pairing.
final class ProbeScanner: NSObject {
    enum Scope: Equatable {
        /// Everything nearby. iOS allows this only with foreground privileges.
        case everything
        /// Only devices that advertise these services. This also works with a dark screen.
        case services([String])
    }

    var onAdvertisement: ((Advertisement) -> Void)?
    var onStateChange: ((CBManagerState) -> Void)?

    private var central: CBCentralManager?
    private var scope: Scope?

    /// Starts scanning, or changes what is being scanned for. The first call shows the
    /// Bluetooth permission prompt.
    func scan(_ scope: Scope) {
        guard scope != self.scope else { return }
        self.scope = scope
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        }
        startScan()
    }

    func stop() {
        scope = nil
        if central?.state == .poweredOn { central?.stopScan() }
    }

    /// With a dark screen, iOS reports each device only once per scan, so a new reading needs
    /// a new scan.
    func restart() {
        guard central?.state == .poweredOn else { return }
        central?.stopScan()
        startScan()
    }

    private func startScan() {
        guard let central, central.state == .poweredOn, let scope else { return }
        let services: [CBUUID]? = switch scope {
        case .everything: nil
        case .services(let uuids): uuids.map { CBUUID(string: $0) }
        }
        central.scanForPeripherals(
            withServices: services,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }
}

// The manager runs on the main queue, so these callbacks are already on the main actor.
extension ProbeScanner: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            startScan()
            onStateChange?(central.state)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? []
        let record = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let advertisement = Advertisement(
            deviceID: peripheral.identifier,
            name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
            rssi: RSSI.intValue,
            serviceUUIDs: (services + overflow).map(\.uuidString),
            manufacturerRecord: record.map { [UInt8]($0) },
            date: Date()
        )
        MainActor.assumeIsolated {
            onAdvertisement?(advertisement)
        }
    }
}
