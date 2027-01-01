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

@Test func fillsOnlyGapsSinceTheLastFill() {
  #expect(room([]).needsFill(at: now))
  #expect(!room(Array(0..<1440)).needsFill(at: now))
  // Recorded for the last hour only: the sensor may hold the rest.
  var recent = room(Array(0..<60))
  #expect(recent.needsFill(at: now))
  // It had nothing older, so don't ask again.
  recent.filledThrough = now.addingTimeInterval(-50 * 60)
  #expect(!recent.needsFill(at: now))
  // Away for a while after that fill.
  var away = room([40, 41, 42])
  away.filledThrough = now.addingTimeInterval(-40 * 60)
  #expect(away.needsFill(at: now))
  away.filledThrough = now.addingTimeInterval(-9 * 60)
  #expect(!away.needsFill(at: now))
  // A clock that was once ahead must not switch filling off.
  away.filledThrough = now.addingTimeInterval(86400)
  #expect(away.needsFill(at: now))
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
