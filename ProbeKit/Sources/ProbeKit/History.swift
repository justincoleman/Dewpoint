import Foundation

public enum HistoryMode: String, CaseIterable, Sendable {
  case classic = "Classic"
  case seriesS = "S-series"

  /// Twenty days, the most a TP357S answers. Asking for more than a sensor holds
  /// returns everything it has, but asking for more than this returns nothing.
  public static let longest = 28800

  /// The likely protocol for an advertised name, such as "TP350S" or "TP357 (1A2B)".
  /// S models answer Classic with live readings only.
  public init(sensorName: String) {
    let model = sensorName.split(separator: " ").first ?? ""
    self = model.uppercased().hasSuffix("S") ? .seriesS : .classic
  }

  public func commands(
    at date: Date, minutes: Int = 1440, zone: TimeZone = .current
  ) -> [[UInt8]] {
    if self == .classic { return [[0xa7, 0, 0, 0, 0, 0x7a]] }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    let clock = [Calendar.Component.year, .month, .day, .hour, .minute, .second].map {
      UInt8(cal.component($0, from: date) % 100)
    }
    let weekday = UInt8((cal.component(.weekday, from: date) + 5) % 7 + 1)
    var sync: [UInt8] = [0xa5] + clock + [weekday]
    sync.append(sync.reduce(0, &+))
    let count = UInt16(min(max(minutes, 1), Self.longest))
    var request: [UInt8] = [1, 9, 0, 0, 0] + clock + [UInt8(count & 255), UInt8(count >> 8)]
    request.append(request.reduce(0, &+))
    return [
      sync, [204, 204, 2, 1, 0, 0, 1, 4, 102, 102], [204, 204, 4, 0, 0, 0, 4, 102, 102],
      [204, 204] + request + [102, 102],
    ]
  }
}

public enum TransferError: Error, LocalizedError {
  case invalid, damaged, empty
  public var errorDescription: String? {
    switch self {
    case .invalid: return "Unexpected history format. No readings saved."
    case .damaged: return "Incomplete or damaged transfer. Move closer and retry."
    case .empty: return "The sensor returned no usable readings."
    }
  }
}

public struct DayTransfer: Sendable {
  private let mode: HistoryMode
  private let anchor: Date
  private let limit: Int
  private var blanks = 0
  private var pages: [Int: [UInt8]] = [:]
  private var stream: [UInt8] = []
  public var progress: Int {
    if mode == .classic { return pages.count * 5 }
    // The frame ends with a checksum and two marker bytes, once they arrive.
    let complete = stream.count > 9 && stream.suffix(2) == [102, 102]
    return max(0, (stream.count - (complete ? 10 : 7)) / 3)
  }

  /// What arrived so far, to tell a short history from a dropped connection.
  public var summary: String {
    switch mode {
    case .classic:
      guard let first = pages.keys.min(), let last = pages.keys.max() else {
        return "No history packets"
      }
      let blank = pages.values.filter { $0.allSatisfy { $0 == 0xff } }.count
      return "\(pages.count) of 288 packets, numbers \(first) to \(last), \(blank) blank"
    case .seriesS:
      guard stream.count >= 7 else { return "No history bytes" }
      let declared = (Int(stream[3]) + 256 * Int(stream[4]) + 65536 * Int(stream[5]) - 1) / 3
      return "\(progress) of \(declared) minutes, \(limit) requested, \(blanks) blank"
    }
  }

  public init(mode: HistoryMode, requestTime: Date, minutes: Int = 1440) {
    self.mode = mode
    limit = mode == .classic ? 1440 : min(max(minutes, 1), HistoryMode.longest)
    anchor = Date(timeIntervalSince1970: floor(requestTime.timeIntervalSince1970 / 60) * 60)
  }

  /// Returns a preview only after a complete window or a verified framed response.
  public mutating func accept(_ packet: [UInt8]) throws -> [Sample]? {
    guard !packet.isEmpty else { return nil }
    var payload: [UInt8]
    switch mode {
    case .classic:
      guard packet[0] == 0xa7 else { return nil }
      guard (19...20).contains(packet.count) else { throw TransferError.invalid }
      let index = Int(packet[1]) + 256 * Int(packet[2])
      guard (1...288).contains(index) else { throw TransferError.invalid }
      let body = Array(packet[4..<19])
      if let previous = pages[index], body != previous { throw TransferError.damaged }
      pages[index] = body
      guard pages.count == 288 else { return nil }
      payload = (1...288).flatMap { pages[$0] ?? [] }
    case .seriesS:
      if stream.isEmpty && packet.first != 0xcc { return nil }
      // The sensor keeps sending live readings between pieces of history.
      if packet.count == 7 && packet.starts(with: [0xc2, 0, 0]) { return nil }
      if stream.isEmpty && packet.count >= 3 && packet[2] != 1 { return nil }
      guard stream.count + packet.count <= limit * 3 + 10 else { throw TransferError.invalid }
      stream += packet
      guard stream.count >= 7 else { return nil }
      let length = Int(stream[3]) + 256 * Int(stream[4]) + 65536 * Int(stream[5])
      guard stream.starts(with: [204, 204, 1]), stream[6] == 0,
        length <= limit * 3 + 1, length % 3 == 1
      else { throw TransferError.invalid }
      guard stream.count >= length + 9 else { return nil }
      guard stream.count == length + 9, stream.suffix(2) == [102, 102],
        stream[2..<(length + 6)].reduce(UInt8(0), &+) == stream[length + 6]
      else { throw TransferError.damaged }
      payload = Array(stream[7..<(length + 6)])
    }
    var samples: [Sample] = []
    for i in stride(from: 0, to: payload.count, by: 3) {
      let raw = UInt16(payload[i]) | UInt16(payload[i + 1]) << 8
      let humidity = Int(payload[i + 2])
      if raw == 65535 && (mode == .classic || humidity == 255) {
        blanks += 1
        continue
      }
      let c = Double(Int16(bitPattern: raw)) / 10
      guard (-50...100).contains(c), humidity <= 100 else { throw TransferError.invalid }
      let age = mode == .classic ? 1439 - i / 3 : i / 3
      samples.append(
        Sample(
          time: anchor.addingTimeInterval(Double(-60 * age)),
          celsius: c, humidity: humidity, battery: "Unknown"))
    }
    guard !samples.isEmpty else { throw TransferError.empty }
    return samples.sorted { $0.time < $1.time }
  }
}
