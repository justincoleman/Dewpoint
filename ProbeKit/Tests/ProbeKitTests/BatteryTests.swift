import Foundation
import Testing

@testable import ProbeKit

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func sample(_ seconds: Double, _ battery: String) -> Sample {
  Sample(time: start.addingTimeInterval(seconds), celsius: 15, humidity: 55, battery: battery)
}
private func hear(_ room: inout Room, _ levels: [String], from second: Int) {
  for (index, level) in levels.enumerated() {
    room.receive(sample(Double(second + index * 2), level))
  }
}

@Test func batteryLevelMustHold() {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(0, "Good"))
  hear(&room, ["Low", "Low", "Low", "Low", "Good", "Low", "Low", "Low", "Low"], from: 2)
  #expect(room.weakBattery == nil)
  hear(&room, ["Unknown", "Low"], from: 100)
  #expect(room.weakBattery == BatteryRecord(level: "Low", since: start.addingTimeInterval(102)))
  hear(&room, Array(repeating: "Good", count: 5), from: 200)
  #expect(room.battery?.level == "Good" && room.weakBattery == nil)
  // A sensor first heard with a weak battery is noticed too.
  var weak = Room(id: UUID(), name: "TP350S", sample: sample(0, "Medium"))
  hear(&weak, Array(repeating: "Medium", count: 4), from: 2)
  #expect(weak.weakBattery?.level == "Medium")
}

@Test func downloadsDontChangeTheBattery() {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(0, "Good"))
  room.fillGaps((1...20).map { sample(Double(-60 * $0), "Low") }, now: start)
  #expect(room.weakBattery == nil)
}

@Test func remindersFollowTheLatestReading() {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(0, "Good"))
  room.alias = "Basement"
  #expect(room.reminders.isEmpty)
  room.remindAfterDays = 3
  #expect(
    room.reminders.map(\.timing)
      == [.once(start.addingTimeInterval(3 * 86400)), .once(start.addingTimeInterval(6 * 86400))])
  hear(&room, Array(repeating: "Low", count: 5), from: 3600)
  #expect(room.reminders.map(\.id) == room.reminderIDs)
  #expect(room.reminders[0].timing == .daily(hour: 18))
  #expect(room.reminders[0].title == "Replace the Basement batteries")
  #expect(room.reminders[1].timing == .once(start.addingTimeInterval(3608 + 3 * 86400)))
  room.remindAfterDays = nil
  #expect(room.reminders.isEmpty)
}
