import Foundation
import Testing

@testable import ProbeKit

private let date = Date(timeIntervalSince1970: 1_800_000_010)
private let framed: [UInt8] = [204, 204, 1, 7, 0, 0, 0, 200, 0, 55, 206, 255, 80, 36, 102, 102]

@Test func requests() {
  #expect(HistoryMode.classic.commands(at: date) == [[167, 0, 0, 0, 0, 122]])
  let d = ISO8601DateFormatter().date(from: "2026-07-17T20:15:42Z")!
  let cmd = HistoryMode.seriesS.commands(at: d, zone: TimeZone(secondsFromGMT: 0)!)
  #expect(cmd[0] == [165, 26, 7, 17, 20, 15, 42, 5, 41])
  #expect(cmd[3] == [204, 204, 1, 9, 0, 0, 0, 26, 7, 17, 20, 15, 42, 160, 5, 46, 102, 102])
}

@Test func fragments() throws {
  for split in 1..<framed.count {
    var d = DayTransfer(mode: .seriesS, requestTime: date)
    #expect(try d.accept(Array(framed.prefix(split))) == nil)
    let s = try #require(try d.accept(Array(framed.dropFirst(split))))
    #expect(s.map(\.celsius) == [-5, 20])
    #expect(s[1].time.timeIntervalSince(s[0].time) == 60)
  }
}

@Test func damaged() {
  for position in [3, 6, 8, 13, 15] {
    var d = DayTransfer(mode: .seriesS, requestTime: date)
    var packet = framed
    packet[position] ^= 1
    #expect(throws: TransferError.self) { try d.accept(packet) }
  }
}

@Test func classicPages() throws {
  var d = DayTransfer(mode: .classic, requestTime: date)
  func page(_ index: Int) -> [UInt8] {
    [167, UInt8(index % 256), UInt8(index / 256), 0]
      + Array(repeating: [UInt8(200), 0, 42], count: 5).flatMap { $0 }
  }
  for i in (2...288).reversed() { #expect(try d.accept(page(i)) == nil) }
  #expect(try d.accept(page(2)) == nil)
  #expect(try d.accept([194, 0, 0]) == nil)
  let samples = try #require(try d.accept(page(1)))
  #expect(samples.count == 1440)
  #expect(samples[1439].time.timeIntervalSince(samples[0].time) == 86340)
  let phone = Sample(time: date, celsius: 17, humidity: 33, battery: "Good")
  var room = Room(id: UUID(), name: "TP350", sample: phone)
  #expect(room.fillGaps(samples, now: date) == 1439)
  #expect(room.fillGaps(samples, now: date) == 0)
  #expect(room.history.last == phone && room.latest == phone)
}

@Test func completeSWindow() throws {
  var frame: [UInt8] = [204, 204, 1, 225, 16, 0, 0]
  for _ in 0..<1440 { frame += [220, 0, 48] }
  frame.append(frame.dropFirst(2).reduce(0, &+))
  frame += [102, 102]
  var t = DayTransfer(mode: .seriesS, requestTime: date)
  var result: [Sample]?
  for offset in stride(from: 0, to: frame.count, by: 49) {
    result = try t.accept(Array(frame.dropFirst(offset).prefix(49)))
  }
  #expect(result?.count == 1440)
  #expect(result?.last?.celsius == 22)
}

@Test func twentyDayTransfer() throws {
  let count = HistoryMode.longest
  let request = HistoryMode.seriesS.commands(at: date, minutes: 99999)[3]
  #expect(Array(request[13..<15]) == [0x80, 0x70])
  #expect(Array(HistoryMode.seriesS.commands(at: date)[3][13..<15]) == [0xa0, 0x05])

  let length = count * 3 + 1
  var frame: [UInt8] = [
    204, 204, 1, UInt8(length & 255), UInt8(length >> 8 & 255), UInt8(length >> 16), 0,
  ]
  for i in 0..<count { frame += i == 5 ? [255, 255, 255] : [102, 0, UInt8(40 + i % 50)] }
  frame.append(frame.dropFirst(2).reduce(0, &+))
  frame += [102, 102]
  var day = DayTransfer(mode: .seriesS, requestTime: date)
  #expect(throws: TransferError.self) { try day.accept(frame) }
  var transfer = DayTransfer(mode: .seriesS, requestTime: date, minutes: count)
  var result: [Sample]?
  for offset in stride(from: 0, to: frame.count, by: 50) {
    #expect(result == nil)
    result = try transfer.accept(Array(frame[offset..<min(offset + 50, frame.count)]))
  }
  let samples = try #require(result)
  #expect(samples.count == count - 1)
  #expect(samples.last!.time.timeIntervalSince(samples[0].time) == Double(count - 1) * 60)
  #expect(transfer.summary == "28800 of 28800 minutes, 28800 requested, 1 blank")
}

@Test func liveReadingDuringSTransfer() throws {
  var d = DayTransfer(mode: .seriesS, requestTime: date)
  #expect(try d.accept(Array(framed.prefix(9))) == nil)
  #expect(try d.accept([0xc2, 0, 0, 0xda, 0, 0x2c, 0x2c]) == nil)
  #expect(try d.accept(Array(framed.dropFirst(9)))?.count == 2)
}

@Test func protocolForName() {
  let names = ["TP350S", "TP357S (1A2B)", "tp350s", "TP357 (1A2S)", "TP350", ""]
  #expect(
    names.map(HistoryMode.init(sensorName:))
      == [.seriesS, .seriesS, .seriesS, .classic, .classic, .classic])
}

@Test func invalidPage() throws {
  var day = DayTransfer(mode: .classic, requestTime: date)
  let page: [UInt8] = [167, 1, 0, 0] + Array(repeating: 0, count: 15)
  #expect(try day.accept(page) == nil)
  var bad = page
  bad[4] = 20
  #expect(throws: TransferError.self) { try day.accept(bad) }
  #expect(throws: TransferError.self) { try day.accept([167]) }
  bad[1] = 0
  #expect(throws: TransferError.self) { try day.accept(bad) }
}

@Test func summaryCountsPackets() throws {
  var day = DayTransfer(mode: .classic, requestTime: date)
  #expect(day.summary == "No history packets")
  for index in 3...5 {
    let value: UInt8 = index == 5 ? 20 : 0xff
    #expect(try day.accept([167, UInt8(index), 0, 0] + Array(repeating: value, count: 15)) == nil)
  }
  #expect(day.summary == "3 of 288 packets, numbers 3 to 5, 2 blank")
}

@Test func expiredPreview() throws {
  let phone = Sample(time: date, celsius: 21, humidity: 54, battery: "Good")
  var room = Room(id: UUID(), name: "TP350", sample: phone)
  let old = Sample(
    time: date.addingTimeInterval(-86401), celsius: 18, humidity: 35, battery: "Unknown")
  #expect(room.fillGaps([old], now: date) == 0)
  #expect(room.history == [phone])
}
