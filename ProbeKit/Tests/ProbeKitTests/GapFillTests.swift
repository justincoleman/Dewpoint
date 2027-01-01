import Foundation
import Testing

@testable import ProbeKit

private let now = Date(timeIntervalSince1970: 1_800_000_010)
private func sample(_ minutesAgo: Double, _ celsius: Double = 20, _ humidity: Int = 45) -> Sample {
  Sample(
    time: now.addingTimeInterval(-60 * minutesAgo), celsius: celsius, humidity: humidity,
    battery: "Good")
}
private func room(_ minutes: [Int]) -> Room {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(0))
  room.fillGaps(minutes.map { sample(Double($0)) }, now: now)
  return room
}

@Test func asksOnlyForTimeSinceTheLastFill() {
  // Never filled: everything the sensor may hold.
  #expect(room([]).fillRequest(at: now) == 28800)
  // It had nothing older than this, so don't ask again.
  var recent = room(Array(0..<60))
  recent.filledThrough = now.addingTimeInterval(-50 * 60)
  #expect(recent.fillRequest(at: now) == nil)
  // A short break asks for a day, and a long one for all of it plus an hour.
  var away = room([40, 41, 42])
  away.filledThrough = now.addingTimeInterval(-40 * 60)
  #expect(away.fillRequest(at: now) == 1440)
  away.filledThrough = now.addingTimeInterval(-3 * 86400)
  #expect(away.fillRequest(at: now) == 3 * 1440 + 60)
  away.filledThrough = now.addingTimeInterval(-60 * 86400)
  #expect(away.fillRequest(at: now) == 28800)
  away.filledThrough = now.addingTimeInterval(-9 * 60)
  #expect(away.fillRequest(at: now) == nil)
  // A clock that was once ahead must not switch filling off.
  away.filledThrough = now.addingTimeInterval(86400)
  #expect(away.fillRequest(at: now) == 28800)
}

@Test func shortenedFillsAreRetriedTwice() {
  var away = room([40, 41, 42])
  let last = now.addingTimeInterval(-5 * 86400)
  away.filledThrough = last
  for _ in 1...2 {
    away.markFilled(at: now, shortened: true)
    #expect(away.filledThrough == last && away.fillRequest(at: now) == 5 * 1440 + 60)
  }
  away.markFilled(at: now, shortened: true)
  #expect(away.filledThrough == now)
  away.filledThrough = last
  away.markFilled(at: now, shortened: false)
  #expect(away.filledThrough == now)
}

@Test func rejectsHistoryThatIsShifted() {
  let phone = room(Array(0..<30))
  // Warm days and cool nights, over four days.
  func reading(_ minutesAgo: Int, shiftedBy shift: Int = 0) -> Sample {
    let angle = Double(minutesAgo + shift) / 1440 * 2 * .pi
    return sample(Double(minutesAgo), 20 + 4 * sin(angle), 45 + Int(8 * sin(angle)))
  }
  var archive = HistoryArchive(directory: .temporaryDirectory)
  archive.add((1440..<4320).map { reading($0) }, to: phone.id)
  let hours = archive.rooms[phone.id]!
  let recent = (0..<30).reversed().map { sample(Double($0)) }
  #expect(phone.agrees(with: (30..<5760).reversed().map { reading($0) } + recent, archive: hours))
  #expect(
    !phone.agrees(
      with: (30..<5760).reversed().map { reading($0, shiftedBy: 360) } + recent, archive: hours))
}

@Test func rejectsDownloadsThatDisagree() {
  let phone = room(Array(0..<30))
  let good = (0..<1440).reversed().map { sample(Double($0), 20.4, 47) }
  #expect(phone.agrees(with: good))
  #expect(!phone.agrees(with: []))
  #expect(!phone.agrees(with: Array(good.dropLast(10))))
  #expect(!phone.agrees(with: good.dropLast() + [sample(0, 24)]))
  #expect(!phone.agrees(with: good.dropLast() + [sample(0, 20, 60)]))
  // The newest reading matches, but the minutes before it don't.
  let shifted = (1..<1440).reversed().map { sample(Double($0), 23, 45) } + [sample(0)]
  #expect(!phone.agrees(with: shifted))
}

@Test func roomsSavedBeforeGapFillingStillLoad() throws {
  let old = """
    [{"id":"11111111-2222-3333-4444-555555555555","name":"TP350S","alias":"",
    "latest":{"time":0,"celsius":20,"humidity":45,"battery":"Good"},"history":[]}]
    """
  let rooms = try JSONDecoder().decode([Room].self, from: Data(old.utf8))
  #expect(rooms[0].autoFill == nil && rooms[0].filledThrough == nil)
  var room = rooms[0]
  room.autoFill = true
  room.filledThrough = now
  let copy = try JSONDecoder().decode(Room.self, from: JSONEncoder().encode(room))
  #expect(copy.autoFill == true && copy.filledThrough == now)
}
