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
    /// Came over a connection instead of a broadcast.
    var isLinked = false

    var broadcast: ProbeBroadcast? {
        manufacturerRecord.flatMap(ProbeBroadcast.init(manufacturerRecord:))
    }

    var isLikelyProbe: Bool {
        ProbeBroadcast.isLikelyProbe(name: name, serviceUUIDs: serviceUUIDs)
    }
}

/// Listens for advertisements, and for the same readings over a connection. A thermometer stops
/// advertising while something is connected to it, such as the TempPro app, so then the app
/// joins that connection. Neither way needs pairing.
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
    /// Thermometers the app is connected to, or waiting to connect to.
    private var links: [UUID: CBPeripheral] = [:]

    private static let linkService = CBUUID(string: ProbeBroadcast.connectionServiceUUID)
    private static let readingCharacteristic = CBUUID(string: ProbeBroadcast.readingCharacteristicUUID)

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
        for id in Array(links.keys) { unlink(id) }
        if central?.state == .poweredOn { central?.stopScan() }
    }

    /// With a dark screen, iOS reports each device only once per scan, so a new reading needs
    /// a new scan.
    func restart() {
        guard central?.state == .poweredOn else { return }
        central?.stopScan()
        startScan()
    }

    /// Joins thermometers that the iPhone is already connected to.
    /// - Parameters:
    ///   - id: The only thermometer to stay connected to, or nil for any.
    ///   - connect: Whether to connect to that one even if nothing else has.
    func refreshLinks(only id: UUID?, connect: Bool) {
        guard let central, central.state == .poweredOn, scope != nil else { return }
        var found = central.retrieveConnectedPeripherals(withServices: [Self.linkService])
        if let id {
            for other in Array(links.keys) where other != id { unlink(other) }
            found.removeAll { $0.identifier != id }
            if connect { found += central.retrievePeripherals(withIdentifiers: [id]) }
        }
        for peripheral in found where links[peripheral.identifier] == nil {
            links[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
    }

    private func unlink(_ id: UUID) {
        guard let peripheral = links.removeValue(forKey: id), central?.state == .poweredOn else { return }
        central?.cancelPeripheralConnection(peripheral)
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
            if central.state != .poweredOn { links = [:] }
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

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { peripheral.discoverServices([Self.linkService]) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        // The next refresh tries again.
        MainActor.assumeIsolated { _ = links.removeValue(forKey: peripheral.identifier) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            // This request doesn't time out, so readings resume when the thermometer is back in range.
            if links[peripheral.identifier] != nil { central.connect(peripheral) }
        }
    }
}

extension ProbeScanner: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for service in peripheral.services ?? [] where service.uuid == Self.linkService {
                peripheral.discoverCharacteristics([Self.readingCharacteristic], for: service)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.readingCharacteristic {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let value = characteristic.value,
              let record = ProbeBroadcast.manufacturerRecord(fromNotification: [UInt8](value))
        else { return }
        let advertisement = Advertisement(
            deviceID: peripheral.identifier,
            name: peripheral.name,
            rssi: 0,
            serviceUUIDs: [],
            manufacturerRecord: record,
            date: Date(),
            isLinked: true
        )
        MainActor.assumeIsolated { onAdvertisement?(advertisement) }
    }
}
