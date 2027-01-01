import CoreBluetooth
import Foundation
import Observation
import ProbeKit

@MainActor @Observable
final class HistorySession: NSObject, @preconcurrency CBCentralManagerDelegate,
  @preconcurrency CBPeripheralDelegate
{
  private let rx = CBUUID(string: "00010203-0405-0607-0809-0A0B0C0D2B10")
  private let tx = CBUUID(string: "00010203-0405-0607-0809-0A0B0C0D2B11")
  private var manager: CBCentralManager?
  private var device: CBPeripheral?
  private var writer: CBCharacteristic?
  private var reader: CBCharacteristic?
  private var deadline: Task<Void, Never>?
  private var minutes = 1440
  private var requested = Date.distantPast
  private var sender: Task<Void, Never>?
  @ObservationIgnored private var transfer: DayTransfer?
  private var remainingServices = 0
  private var mode = HistoryMode.classic
  /// Receives the readings of a download nobody asked for by hand, instead of a preview.
  @ObservationIgnored private var completion: (([Sample]) -> Void)?
  private(set) var automatic = false
  /// The sensor ignored the full request, so this is only the last day.
  private(set) var shortened = false
  private(set) var target: UUID?
  private(set) var busy = false
  private(set) var message = ""
  private(set) var trace = ""
  private(set) var preview = [Sample]()

  func start(
    _ room: Room, mode: HistoryMode, minutes: Int = HistoryMode.longest,
    completion: (([Sample]) -> Void)? = nil
  ) {
    guard !busy else { return }
    self.completion = completion
    self.minutes = mode == .classic ? 1440 : minutes
    automatic = completion != nil
    shortened = false
    target = room.id
    self.mode = mode
    preview = []
    busy = true
    message = "Connecting to \(room.title)…"
    trace = "\(room.name) · \(mode.rawValue)" + (automatic ? " · Automatic" : "")
    manager = CBCentralManager(delegate: self, queue: .main)
    wait(seconds: 45)
  }

  /// Gives up after this long without progress. Each piece of history starts it again.
  private func wait(seconds: Int) {
    deadline?.cancel()
    deadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
      guard let self else { return }
      if self.transfer?.progress == 0, self.minutes > 1440, let device = self.device {
        // This sensor may not accept long requests, so try a single day.
        self.trace += "\nNo answer to \(self.minutes) minutes. Trying 1440."
        self.minutes = 1440
        self.shortened = true
        self.request(from: device)
        return
      }
      let ignored = self.transfer?.progress == 0
      let other = self.mode == .classic ? HistoryMode.seriesS : .classic
      self.finish(
        self.automatic
          ? "Couldn’t fill gaps this time. Dewpoint tries again when you next open it."
          : ignored
            ? "No history came back, so nothing was saved. Try \(other.rawValue)."
            : "Timed out. No data saved. Move closer, close other sensor apps and retry.")
    }
  }

  func finish(_ status: String) {
    if let transfer {
      let seconds = Int(Date().timeIntervalSince(requested))
      trace += "\n\(transfer.summary), \(seconds) seconds\n" + status
    }
    busy = false
    automatic = false
    completion = nil
    deadline?.cancel()
    sender?.cancel()
    manager?.delegate = nil
    device?.delegate = nil
    if let device, manager?.state == .poweredOn { manager?.cancelPeripheralConnection(device) }
    manager = nil
    device = nil
    reader = nil
    writer = nil
    transfer = nil
    message = status
  }

  /// Offers readings for review.
  func propose(_ samples: [Sample], _ status: String) {
    preview = samples
    message = status
  }

  func clear(_ status: String = "") {
    preview = []
    finish(status)
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard central === manager, let target else { return }
    switch central.state {
    case .poweredOn:
      guard device == nil else { return }
      guard let p = central.retrievePeripherals(withIdentifiers: [target]).first else {
        return finish("Wait for a fresh live reading, then retry.")
      }
      device = p
      p.delegate = self
      central.connect(p)
    case .unknown, .resetting: break
    default: finish("Bluetooth is unavailable.")
    }
  }

  func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
    guard central === manager, p === device else { return }
    message = "Checking sensor services…"
    p.discoverServices(nil)
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?)
  {
    if central === manager { finish(error?.localizedDescription ?? "Connection failed.") }
  }

  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?
  ) {
    if central === manager { finish("Sensor disconnected. No data saved.") }
  }

  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard p === device else { return }
    guard error == nil, let services = p.services, !services.isEmpty else {
      return finish("No sensor services found.")
    }
    remainingServices = services.count
    for service in services {
      trace += "\nService " + service.uuid.uuidString
      p.discoverCharacteristics([rx, tx], for: service)
    }
  }

  func peripheral(
    _ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard p === device, reader == nil else { return }
    remainingServices -= 1
    let list = service.characteristics ?? []
    guard
      let input = list.first(where: {
        $0.uuid == rx && ($0.properties.contains(.notify) || $0.properties.contains(.indicate))
      }),
      let output = list.first(where: {
        $0.uuid == tx
          && ($0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse))
      })
    else {
      if remainingServices == 0 { finish("No compatible history service. See diagnostics.") }
      return
    }
    reader = input
    writer = output
    p.setNotifyValue(true, for: input)
  }

  func peripheral(
    _ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?
  ) {
    guard p === device, c === reader else { return }
    guard error == nil, c.isNotifying else { return finish("Couldn’t enable history responses.") }
    request(from: p)
  }

  private func request(from p: CBPeripheral) {
    guard let writer else { return }
    message = "Requesting stored history…"
    transfer = nil
    wait(seconds: 25)
    let commands = mode.commands(at: .now, minutes: minutes)
    sender?.cancel()
    sender = Task { [weak self] in
      for (index, command) in commands.enumerated() {
        if index > 0 {
          do { try await Task.sleep(for: .milliseconds(index == 1 ? 1000 : 220)) } catch { return }
        }
        guard let self, self.device === p, !Task.isCancelled else { return }
        let type: CBCharacteristicWriteType =
          writer.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        if type == .withoutResponse && !p.canSendWriteWithoutResponse {
          return self.finish("Sensor busy. Retry the download.")
        }
        var outgoing = command
        if index == commands.count - 1 {
          let now = Date()
          self.requested = now
          self.transfer = DayTransfer(mode: self.mode, requestTime: now, minutes: self.minutes)
          outgoing = self.mode.commands(at: now, minutes: self.minutes)[index]
        }
        p.writeValue(Data(outgoing), for: writer, type: type)
      }
    }
  }

  func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
    if p === device, let error { finish(error.localizedDescription) }
  }

  func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    guard p === device, c === reader else { return }
    guard error == nil, let data = c.value else { return finish("Couldn’t read history.") }
    if trace.count < 850 {
      trace += "\nRX " + data.prefix(24).map { String(format: "%02X", $0) }.joined(separator: " ")
    }
    guard let before = transfer?.progress else { return }
    do {
      if let samples = try transfer?.accept(Array(data)) {
        if let completion {
          finish("")
          return completion(samples)
        }
        preview = samples
        finish("Received \(samples.count) readings. Review before saving.")
      } else if let n = transfer?.progress, n > 0 {
        message = "Receiving history · \(n) minutes"
        if n > before { wait(seconds: 15) }
      }
    } catch { finish(error.localizedDescription) }
  }
}
