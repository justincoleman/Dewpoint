import CoreBluetooth
import Foundation
import Observation
import ProbeKit
import WidgetKit

@MainActor @Observable
final class Monitor: NSObject, @preconcurrency CBCentralManagerDelegate {
  let sync = HistorySession()
  let reminders = Reminders()
  let weather = OutdoorWeather()
  private var central: CBCentralManager?
  private var active = false
  private var lastSave = Date.distantPast
  private var lastWidget = Date.distantPast
  private var lastPacket: [UUID: Date] = [:]
  /// Recent signal strength, which is never saved.
  private(set) var signals = [UUID: (strength: Double, time: Date)]()
  /// Names of sensors the person removed, so their broadcasts don't add them again.
  private(set) var removed =
    UserDefaults.standard.dictionary(forKey: "removed") as? [String: String] ?? [:]
  /// Automatic fills that haven't succeeded, so a failure isn't repeated every few seconds.
  private var fillAttempts: [UUID: Date] = [:]
  var status = "Starting Bluetooth…"
  private var blocked = false
  /// Something the person needs to fix before readings can arrive or be saved.
  var problem: String? {
    if let storageError { return storageError }
    if !archive.unreadable.isEmpty { return "Couldn’t load long-term history." }
    return blocked ? status : nil
  }
  var diagnostics = [String: String]()
  var rooms = [Room]()
  var selected: UUID?
  var fahrenheit = !UserDefaults.standard.bool(forKey: "metric")
  var room: Room? { rooms.first { $0.id == selected } ?? rooms.first }
  private let file = URL.documentsDirectory.appending(path: "rooms.json")
  var storageError: String?
  /// Set when rooms.json exists but can't be read, so saving never replaces it.
  private var loadFailed = false
  private(set) var archive = HistoryArchive(directory: .documentsDirectory)
  private var lastArchive = Date.distantPast

  var previewMode: Bool {
    #if DEBUG && targetEnvironment(simulator)
      ProcessInfo.processInfo.arguments.contains("-DewpointPreview")
    #else
      false
    #endif
  }
  override init() {
    super.init()
    #if DEBUG && targetEnvironment(simulator)
      if previewMode {
        let now = Date()
        for i in 0...1 {
          let id = UUID()
          let samples = (0..<1440).compactMap { minute -> Sample? in
            let t = Double(minute) / 1440 * 2 * Double.pi
            let humidity = 46 + i * 5 - Int((6 * sin(t)).rounded())
            return Sample.decode(
              name: "TP350", bytes: [194, UInt8(220 - i * 9), 0, UInt8(humidity), 2, 44],
              at: now.addingTimeInterval(Double(minute - 1439) * 60))
          }
          guard let last = samples.last else { continue }
          var r = Room(id: id, name: "TP350", sample: last)
          r.alias = i == 0 ? "Living Room" : "Bedroom"
          r.fillGaps(samples, now: now)
          rooms.append(r)
          // A year of hourly readings with daily and seasonal swings and one gap.
          archive.add(
            (1...(365 * 48)).compactMap { half in
              let days = Double(half) / 48
              guard !(40..<47).contains(days) else { return nil }
              let season = cos(days / 365 * 2 * .pi)
              let daily = sin(days * 2 * .pi)
              return Sample.decode(
                name: "TP350",
                bytes: [
                  194, UInt8(215 - i * 9 - Int(18 * season + 12 * daily)), 0,
                  UInt8(48 + i * 4 - Int(9 * season + 5 * daily)), 2, 44,
                ], at: now.addingTimeInterval(-days * 86400))
            }, to: id)
        }
        selected = rooms.first?.id
        status = "Simulator · Sample readings"
        return
      }
    #endif
    if FileManager.default.fileExists(atPath: file.path) {
      do { rooms = try JSONDecoder().decode([Room].self, from: Data(contentsOf: file)) } catch {
        loadFailed = true
        storageError = "Couldn’t load saved readings."
      }
    }
    for room in rooms { archive.add(room.history, to: room.id) }
    findEvents()
    selected =
      UUID(uuidString: UserDefaults.standard.string(forKey: "room") ?? "") ?? rooms.first?.id
  }

  func setActive(_ enabled: Bool) {
    guard !previewMode else { return }
    active = enabled
    if enabled {
      fillAttempts = fillAttempts.filter { Date().timeIntervalSince($0.value) < 600 }
      if let central {
        centralManagerDidUpdateState(central)
      } else {
        central = CBCentralManager(delegate: self, queue: .main)
      }
    } else {
      // Leaving isn't a failure, so the next visit may try again at once.
      if sync.automatic, let target = sync.target { fillAttempts[target] = nil }
      if sync.busy { sync.clear("Download cancelled when Dewpoint left the foreground.") }
      central?.stopScan()
      save(force: true)
    }
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    blocked = [.unauthorized, .poweredOff, .unsupported].contains(central.state)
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
    guard removed[id.uuidString] == nil else { return }
    let now = Date()
    if RSSI.intValue < 0 {  // 127 means the strength is unknown.
      let before = signals[id].flatMap { now.timeIntervalSince($0.time) < 15 ? $0.strength : nil }
      signals[id] = (before.map { $0 * 0.7 + RSSI.doubleValue * 0.3 } ?? RSSI.doubleValue, now)
    }
    if let previous = lastPacket[id], now.timeIntervalSince(previous) < 2 { return }
    lastPacket[id] = now
    let value = Sample.decode(name: name, bytes: Array(data), at: now)
    let key = name + " · " + String(id.uuidString.prefix(4))
    diagnostics[String(key)] =
      (value == nil ? "Unrecognized  " : "")
      + data.map { String(format: "%02X", $0) }.joined(separator: " ")
      + "\nAdvertised services: "
      + ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
        .map(\.uuidString).joined(separator: ", ") ?? "none")
    guard let value else { return }
    if let index = rooms.firstIndex(where: { $0.id == id }) {
      let battery = rooms[index].battery?.level
      rooms[index].receive(value)
      reminders.update(rooms[index], force: rooms[index].battery?.level != battery)
    } else {
      rooms.append(Room(id: id, name: name, sample: value))
      if selected == nil { selected = id }
    }
    save()
    fillIfNeeded(id)
  }

  /// Changes a room's own settings and saves them.
  func update(_ id: UUID, _ change: (inout Room) -> Void) {
    guard let index = rooms.firstIndex(where: { $0.id == id }) else { return }
    change(&rooms[index])
    save(force: true)
  }

  /// Alerts to show for each room, refreshed whenever readings are saved.
  private(set) var events = [UUID: [RoomEvent]]()

  private func findEvents() {
    for room in rooms {
      events[room.id] = RoomEvent.find(
        archive.rooms[room.id] ?? [], limits: room.limits ?? AlertLimits(),
        since: Date().addingTimeInterval(-7 * 86400), dismissed: room.dismissed ?? [])
    }
  }

  /// Deletes a sensor and its history, and stops its broadcasts from adding it again.
  func remove(_ id: UUID) {
    guard !previewMode, !loadFailed, let index = rooms.firstIndex(where: { $0.id == id }) else {
      return
    }
    if sync.target == id { sync.clear() }
    var remaining = rooms
    let room = remaining.remove(at: index)
    do {
      // save() skips an empty list, so the file is written here.
      try JSONEncoder().encode(remaining).write(to: file, options: .atomic)
      rooms = remaining
      removed[id.uuidString] = room.title
      UserDefaults.standard.set(removed, forKey: "removed")
      reminders.cancel(room)
      signals[id] = nil
      if selected == id { selected = rooms.first?.id }
      if rooms.isEmpty {
        UserDefaults(suiteName: Snapshot.group)?.removeObject(forKey: "snapshot")
        WidgetCenter.shared.reloadAllTimelines()
      }
      try archive.remove(id)
      save(force: true)
    } catch { storageError = "Couldn’t remove the sensor completely. Try again." }
  }

  func allowAgain(_ id: String) {
    removed[id] = nil
    UserDefaults.standard.set(removed, forKey: "removed")
  }

  func restore(_ backup: Backup) throws {
    guard !loadFailed, archive.unreadable.isEmpty else { throw CocoaError(.fileWriteUnknown) }
    var merged = rooms
    for room in backup.rooms {
      if let index = merged.firstIndex(where: { $0.id == room.id }) {
        merged[index].merge(room, now: .now)
      } else {
        merged.append(room)
      }
    }
    for history in backup.history where merged.contains(where: { $0.id == history.id }) {
      archive.merge(history.hours, to: history.id)
    }
    try archive.save()
    try JSONEncoder().encode(merged).write(to: file, options: .atomic)
    rooms = merged
    for room in backup.rooms { allowAgain(room.id.uuidString) }
    if selected == nil { selected = rooms.first?.id }
    save(force: true)
    // A reinstalled app has to ask for notifications again.
    let reminding = rooms.filter { $0.remindAfterDays != nil }
    if !reminding.isEmpty {
      Task {
        if await reminders.allow() { for room in reminding { reminders.update(room, force: true) } }
      }
    }
  }

  /// Turning reminders on asks for permission to send notifications.
  func setReminder(days: Int?, for id: UUID) async {
    guard !previewMode else { return }
    if days != nil { guard await reminders.allow() else { return } }
    guard let index = rooms.firstIndex(where: { $0.id == id }) else { return }
    rooms[index].remindAfterDays = days
    save(force: true)
    reminders.update(rooms[index], force: true)
  }

  func setAutoFill(_ enabled: Bool, for id: UUID) {
    guard let index = rooms.firstIndex(where: { $0.id == id }) else { return }
    rooms[index].autoFill = enabled
    fillAttempts[id] = nil
    save(force: true)
  }

  /// Fetches what the sensor recorded while Dewpoint was closed. Runs right after a
  /// live reading, when the sensor is known to be in range.
  private func fillIfNeeded(_ id: UUID) {
    guard !sync.busy, sync.preview.isEmpty, storageError == nil, fillAttempts[id] == nil,
      let room = rooms.first(where: { $0.id == id }), room.autoFill == true,
      HistoryMode(sensorName: room.name) == .seriesS, let minutes = room.fillRequest(at: .now)
    else { return }
    fillAttempts[id] = .now
    sync.start(room, mode: .seriesS, minutes: minutes) { [weak self] samples in
      guard let self, let room = self.rooms.first(where: { $0.id == id }) else { return }
      if room.agrees(with: samples, archive: self.archive.rooms[id] ?? []) {
        self.add(samples, to: id)
        if self.storageError == nil, !self.sync.shortened { self.fillAttempts[id] = nil }
      } else if id == self.room?.id {
        self.sync.propose(
          samples, "Downloaded readings don’t match the live ones. Review before saving.")
      }
    }
  }

  func importPreview() {
    guard !previewMode, storageError == nil, let id = sync.target, id == room?.id,
      !sync.preview.isEmpty
    else { return }
    add(sync.preview, to: id)
  }

  private func add(_ samples: [Sample], to id: UUID) {
    guard let index = rooms.firstIndex(where: { $0.id == id }) else { return }
    var updated = rooms
    updated[index].fillGaps(samples, now: .now)
    updated[index].markFilled(at: .now, shortened: sync.shortened)
    do {
      try JSONEncoder().encode(updated).write(to: file, options: .atomic)
      rooms = updated
      // Minute readings only last a day, so older ones go straight into the hourly history.
      archive.add(samples, to: id)
      let oldest = samples.first?.time.formatted(date: .abbreviated, time: .shortened) ?? ""
      sync.clear("Filled gaps in \(updated[index].title) back to \(oldest).")
      save(force: true)
    } catch { storageError = "Import failed. Saved history was unchanged." }
  }

  func select(_ id: UUID?) {
    guard let id, id != room?.id else { return }
    if !sync.automatic { sync.clear() }
    selected = id
    save(force: true)
  }

  func rename(_ id: UUID, to alias: String) {
    guard let index = rooms.firstIndex(where: { $0.id == id }) else { return }
    let alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
    guard alias != rooms[index].alias else { return }
    rooms[index].alias = alias
    save(force: true)
    if rooms[index].remindAfterDays != nil { reminders.update(rooms[index], force: true) }
  }

  func save(force: Bool = false) {
    guard !previewMode else { return }
    guard let room else { return }
    if force || Date().timeIntervalSince(lastSave) >= 60 {
      UserDefaults.standard.set(room.id.uuidString, forKey: "room")
      UserDefaults.standard.set(!fahrenheit, forKey: "metric")
      if !loadFailed {
        for room in rooms { archive.add(room.history, to: room.id) }
        findEvents()
        do {
          // Hourly history goes first, because minute readings expire from rooms.json.
          if force || Date().timeIntervalSince(lastArchive) >= 3600 {
            try archive.save()
            lastArchive = Date()
          }
          try JSONEncoder().encode(rooms).write(to: file, options: .atomic)
          lastSave = Date()
          storageError = nil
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
