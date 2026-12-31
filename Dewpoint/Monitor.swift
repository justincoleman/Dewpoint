import CoreBluetooth
import Foundation
import Observation
import ProbeKit
import WidgetKit

@MainActor @Observable
final class Monitor: NSObject, @preconcurrency CBCentralManagerDelegate {
  let sync = HistorySession()
  private var central: CBCentralManager?
  private var active = false
  private var lastSave = Date.distantPast
  private var lastWidget = Date.distantPast
  private var lastPacket: [UUID: Date] = [:]
  var status = "Starting Bluetooth…"
  var diagnostics = [String: String]()
  var rooms = [Room]()
  var selected: UUID?
  var fahrenheit = !UserDefaults.standard.bool(forKey: "metric")
  var room: Room? { rooms.first { $0.id == selected } ?? rooms.first }
  private let file = URL.documentsDirectory.appending(path: "rooms.json")
  var storageError: String?

  override init() {
    super.init()
    if FileManager.default.fileExists(atPath: file.path) {
      do { rooms = try JSONDecoder().decode([Room].self, from: Data(contentsOf: file)) } catch {
        storageError = "Couldn’t load saved readings."
      }
    }
    selected =
      UUID(uuidString: UserDefaults.standard.string(forKey: "room") ?? "") ?? rooms.first?.id
  }

  func setActive(_ enabled: Bool) {
    active = enabled
    if enabled {
      if let central {
        centralManagerDidUpdateState(central)
      } else {
        central = CBCentralManager(delegate: self, queue: .main)
      }
    } else {
      if sync.busy { sync.clear("Download cancelled when Dewpoint left the foreground.") }
      central?.stopScan()
      save(force: true)
    }
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    switch central.state {
    case .poweredOn:
      guard active else { return }
      status = "Scanning for nearby sensors"
      central.scanForPeripherals(
        withServices: nil,
        options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    case .unauthorized: status = "Allow Bluetooth for Dewpoint in Settings."
    case .poweredOff: status = "Turn on Bluetooth to update readings."
    case .unsupported: status = "Bluetooth unavailable. Use a physical iPhone."
    default: status = "Starting Bluetooth…"
    }
  }

  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    guard active,
      let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
      name.uppercased().hasPrefix("TP3"),
      let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
    else { return }
    let id = peripheral.identifier
    let now = Date()
    if let previous = lastPacket[id], now.timeIntervalSince(previous) < 2 { return }
    lastPacket[id] = now
    let value = Sample.decode(name: name, bytes: Array(data), at: now)
    let key = name + " · " + String(id.uuidString.prefix(4))
    diagnostics[String(key)] =
      (value == nil ? "Unrecognized  " : "")
      + data.map { String(format: "%02X", $0) }.joined(separator: " ")
    guard let value else { return }
    if let index = rooms.firstIndex(where: { $0.id == id }) {
      rooms[index].receive(value)
    } else {
      rooms.append(Room(id: id, name: name, sample: value))
      if selected == nil { selected = id }
    }
    save()
  }

  func importPreview() {
    guard storageError == nil, let id = sync.target, id == room?.id,
      let index = rooms.firstIndex(where: { $0.id == id }), !sync.preview.isEmpty
    else { return }
    var updated = rooms
    let count = updated[index].fillGaps(sync.preview, now: .now)
    do {
      try JSONEncoder().encode(updated).write(to: file, options: .atomic)
      rooms = updated
      sync.clear("Added \(count) missing minutes to \(updated[index].title).")
    } catch { storageError = "Import failed. Saved history was unchanged." }
  }

  func rename(_ alias: String) {
    guard let index = rooms.firstIndex(where: { $0.id == room?.id }) else { return }
    rooms[index].alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
    save(force: true)
  }

  func save(force: Bool = false) {
    guard let room else { return }
    if force || Date().timeIntervalSince(lastSave) >= 60 {
      UserDefaults.standard.set(room.id.uuidString, forKey: "room")
      UserDefaults.standard.set(!fahrenheit, forKey: "metric")
      if storageError == nil {
        do {
          try JSONEncoder().encode(rooms).write(to: file, options: .atomic)
          lastSave = Date()
        } catch { storageError = "Couldn’t save readings. Check available storage." }
      }
    }
    if force || Date().timeIntervalSince(lastWidget) >= 900 {
      let snapshot = Snapshot(room: room, fahrenheit: fahrenheit)
      UserDefaults(suiteName: Snapshot.group)?.set(
        try? JSONEncoder().encode(snapshot), forKey: "snapshot")
      WidgetCenter.shared.reloadAllTimelines()
      lastWidget = Date()
    }
  }
}
