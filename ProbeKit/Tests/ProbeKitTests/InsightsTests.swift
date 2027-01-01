import Foundation
import Testing

@testable import ProbeKit

private let utc: Calendar = {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  return calendar
}()
/// Midnight UTC.
private let midnight = Date(timeIntervalSince1970: 1_800_057_600)

private func sample(_ time: Date, _ celsius: Double, _ humidity: Int) -> Sample {
  Sample(time: time, celsius: celsius, humidity: humidity, battery: "Good")
}
/// Hours from `start`, each with twelve identical readings. Nil leaves an hour out.
private func hours(_ start: Date, _ values: [(Double, Int)?]) -> [HourSummary] {
  HourSummary.hours(
    values.enumerated().flatMap { index, value in
      value.map { value in
        (0..<12).map {
          sample(start.addingTimeInterval(Double(index * 3600 + $0 * 300)), value.0, value.1)
        }
      } ?? []
    })
}

@Test func dampSummaryCountsRecordedHours() throws {
  #expect(
    DampSummary(
      hours(midnight, Array(repeating: (15, 70), count: 11)), from: midnight, calendar: utc) == nil)
  // Damp 0:00 to 5:00, dry for the rest of the day, twice, with one missing hour.
  var day: [(Double, Int)?] =
    Array(repeating: (15, 65), count: 5) + Array(repeating: (15, 50), count: 19)
  day += day
  day[26] = nil
  let summary = try #require(DampSummary(hours(midnight, day), from: midnight, calendar: utc))
  #expect(summary.recorded == 47 && summary.damp == 9 && summary.longestRun == 5)
  #expect(summary.mostly == .overnight && summary.moldRisk == .low)
  #expect(DampSummary(hours(midnight, day), from: midnight, limit: 70, calendar: utc)?.damp == 0)
}

@Test func moldRiskFollowsTheLongestRun() {
  func risk(_ values: [(Double, Int)?]) -> DampSummary.MoldRisk? {
    DampSummary(hours(midnight, values), from: midnight, calendar: utc)?.moldRisk
  }
  let damp: (Double, Int)? = (15, 60)
  #expect(risk(Array(repeating: damp, count: 23)) == .low)
  #expect(risk(Array(repeating: damp, count: 24)) == .watch)
  #expect(risk(Array(repeating: damp, count: 48)) == .raised)
  // Nobody knows what happened in a missing hour, so it ends the run.
  #expect(
    risk(Array(repeating: damp, count: 30) + [nil] + Array(repeating: damp, count: 30)) == .watch)
}

@Test func weeksNeedEnoughHours() throws {
  let end = midnight.addingTimeInterval(14 * 86400 - 1)
  let two = hours(
    midnight, Array(repeating: (14, 50), count: 168) + Array(repeating: (16, 58), count: 168))
  let weeks = try #require(WeekComparison(two, endingAt: end))
  #expect(weeks.previousHumidity == 50 && weeks.humidity == 58)
  #expect(abs(weeks.celsius - weeks.previousCelsius - 2) < 0.001)
  #expect(WeekComparison(Array(two.suffix(190).prefix(185)), endingAt: end) == nil)
}

@Test func typicalDayNeedsThreeDays() {
  let day: [(Double, Int)?] = (0..<24).map { (15, 40 + $0) }
  #expect(TypicalHour.day(hours(midnight, day + day), from: midnight, calendar: utc).isEmpty)
  let typical = TypicalHour.day(hours(midnight, day + day + day), from: midnight, calendar: utc)
  #expect(typical.map(\.hour) == Array(0..<24))
  #expect(typical[7].humidity == 47)
}

@Test func changeComparesWithThreeHoursAgo() throws {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(midnight, 15, 50))
  #expect(room.change() == nil)
  room.fillGaps(
    (1...200).map { sample(midnight.addingTimeInterval(Double(-60 * $0)), 14, 44) }, now: midnight)
  let change = try #require(room.change())
  #expect(change.humidity == 6 && abs(change.celsius - 1) < 0.001)
  #expect(try #require(change.dewPoint) > 0)
}

@Test func eventsJoinAndStayDismissed() {
  let limits = AlertLimits()
  // Damp on and off around the limit is one event.
  let wobble = hours(midnight, [(15, 55), (15, 62), (15, 58), (15, 64), (15, 57)])
  let events = RoomEvent.find(wobble, limits: limits, since: .distantPast)
  #expect(events.map(\.kind) == [.damp])
  #expect(events[0].hours == 2 && events[0].extreme == 64)
  #expect(events[0].start == midnight.addingTimeInterval(3600))
  // Seen once, it doesn't come back while it continues.
  let longer = hours(
    midnight, [(15, 55), (15, 62), (15, 58), (15, 64), (15, 57), (15, 63), (15, 68)])
  #expect(RoomEvent.find(longer, limits: limits, since: .distantPast, dismissed: events).isEmpty)
  // Another kind, or the same kind much later, does.
  let later = hours(
    midnight,
    [(15, 55), (15, 62), (15, 58), (15, 64)] + Array(repeating: (15, 50), count: 8) + [(3, 62)])
  #expect(
    RoomEvent.find(later, limits: limits, since: .distantPast, dismissed: events).map(\.kind)
      .contains(.damp))
  // Much worse than what was dismissed, it's shown again.
  let chill = hours(midnight, [(3.8, 50)])
  let seen = RoomEvent.find(chill, limits: limits, since: .distantPast)
  let freeze = hours(midnight, [(3.8, 50), (2.9, 50), (1.5, 50)])
  #expect(seen.map(\.kind) == [.cold])
  #expect(
    RoomEvent.find(freeze, limits: limits, since: .distantPast, dismissed: seen).map(\.extreme)
      == [1.5])
  let long = hours(midnight, Array(repeating: (3.8, 50), count: 25))
  #expect(RoomEvent.find(long, limits: limits, since: .distantPast, dismissed: seen).count == 1)
  // Crossing freezing always counts, however small the drop.
  let near = RoomEvent.find(
    hours(midnight, [(1.5, 50)]), limits: limits, since: .distantPast)
  let frozen = hours(midnight, [(1.5, 50), (-0.4, 50)])
  #expect(
    RoomEvent.find(frozen, limits: limits, since: .distantPast, dismissed: near).map(\.kind)
      == [.cold])
  // Nine damp days still count, although they began more than a week ago.
  let week = midnight.addingTimeInterval(2 * 86400)
  let wet = hours(midnight, Array(repeating: (15, 70), count: 9 * 24))
  #expect(RoomEvent.find(wet, limits: limits, since: week).map(\.hours) == [216])
  var off = limits
  off.enabled = false
  #expect(RoomEvent.find(wobble, limits: off, since: .distantPast).isEmpty)
}

@Test func eventsCoverColdDryAndJumps() {
  let found = RoomEvent.find(
    hours(midnight, [(10, 45), (10, 56), (3, 56), (3, 25), nil, (12, 50)]), limits: AlertLimits(),
    since: .distantPast)
  #expect(Set(found.map(\.kind)) == [.jump, .drop, .cold, .dry])
  #expect(found.first { $0.kind == .jump }?.extreme == 11)
  #expect(found.first { $0.kind == .cold }?.hours == 2)
  // Too few readings to judge, and no comparison across a missing hour.
  let brief = HourSummary.hours([sample(midnight, 15, 90)])
  #expect(RoomEvent.find(brief, limits: AlertLimits(), since: .distantPast).isEmpty)
  #expect(
    RoomEvent.find(
      hours(midnight, [(15, 40), nil, (15, 55)]), limits: AlertLimits(), since: .distantPast
    )
    .isEmpty)
}

@Test func airingUsesDewPoints() {
  let basement = sample(midnight, 15, 60)  // Dew point about 7.3°C.
  func air(_ dewPoint: Double, _ hour: Double = 0) -> OutdoorAir {
    OutdoorAir(time: midnight.addingTimeInterval(hour * 3600), celsius: 20, dewPoint: dewPoint)
  }
  #expect(Airing(room: basement, outdoor: air(3)) == .drier)
  #expect(Airing(room: basement, outdoor: air(8)) == .same)
  #expect(Airing(room: basement, outdoor: air(11)) == .damper)
  #expect(Airing(room: basement, outdoor: air(16)) == .condensation)
  #expect(
    Airing.bestTime(room: basement, now: air(11), forecast: [air(9, 1), air(2, 5), air(4, 6)])
      == air(2, 5))
  #expect(Airing.bestTime(room: basement, now: air(3), forecast: [air(2, 5)]) == nil)
  #expect(Airing.bestTime(room: basement, now: air(12), forecast: [air(9, 1)]) == nil)
}

@Test func batterySetsAreLoggedOnce() {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(midnight, 15, 50))
  for i in 1...5 {
    room.receive(
      Sample(
        time: midnight.addingTimeInterval(Double(i)), celsius: 15, humidity: 50, battery: "Low"))
  }
  #expect(room.batteryChanges == nil)
  let day = midnight.addingTimeInterval(86400 * 3)
  room.logBatteryChange(day)
  for i in 1...5 { room.receive(sample(day.addingTimeInterval(Double(i)), 15, 50)) }
  #expect(room.batteryChanges == [day])
  room.removeBatteryChange(day)
  #expect(room.batteryChanges == [])
}

@Test func backupRoundTrip() throws {
  let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  var room = Room(id: UUID(), name: "TP350S", sample: sample(midnight, 15, 50))
  room.alias = "=Base\"ment"
  room.logBatteryChange(midnight)
  var archive = HistoryArchive(directory: folder)
  let recorded = (0..<40).map { sample(midnight.addingTimeInterval(Double($0 * 60)), 15.5, 50) }
  archive.add(recorded, to: room.id)
  try archive.save()
  let data = try JSONEncoder().encode(Backup(rooms: [room], archive: archive))

  // Into a phone that already has a fuller version of the same hour and its own name.
  let backup = try Backup.read(data, now: midnight)
  var other = Room(id: room.id, name: "TP350S", sample: sample(midnight, 15, 50))
  other.alias = "Cellar"
  other.merge(backup.rooms[0], now: midnight)
  #expect(other.alias == "Cellar" && other.batteryChanges == [midnight])
  var fuller = HistoryArchive(directory: folder.appending(path: "none"))
  fuller.add(
    (0..<60).map { sample(midnight.addingTimeInterval(Double($0 * 60)), 15, 52) }, to: room.id)
  fuller.merge(backup.history[0].hours, to: room.id)
  #expect(fuller.rooms[room.id]?.map(\.count) == [60])
  var empty = HistoryArchive(directory: folder.appending(path: "none"))
  empty.merge(backup.history[0].hours, to: room.id)
  #expect(empty.rooms[room.id] == archive.rooms[room.id])

  let csv = Backup.csv([room], archive).split(separator: "\n")
  #expect(csv.count == 2)
  #expect(
    csv[1].hasPrefix("\"'=Base\"\"ment\",") && csv[1].hasSuffix(",40,50.0,50,50,15.5,15.5,15.5"))

  #expect(throws: Backup.Problem.self) { try Backup.read(Data("{}".utf8)) }
  let bad = String(decoding: data, as: UTF8.self).replacingOccurrences(
    of: "\"n\":40", with: "\"n\":0")
  #expect(throws: Backup.Problem.self) { try Backup.read(Data(bad.utf8), now: midnight) }

  // Values that would crash, or hide later readings, are refused before anything is saved.
  func refuses(_ change: (inout [String: Any]) -> Void) throws -> Bool {
    var root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    var rooms = root["rooms"] as! [[String: Any]]
    change(&rooms[0])
    root["rooms"] = rooms
    let changed = try JSONSerialization.data(withJSONObject: root)
    return (try? Backup.read(changed, now: midnight)) == nil
  }
  let reading: [String: Any] = ["time": 0, "celsius": 20, "humidity": 45, "battery": "Good"]
  #expect(try !refuses { $0["latest"] = reading })
  #expect(try refuses { $0["latest"] = reading.merging(["celsius": 1e300]) { $1 } })
  #expect(try refuses { $0["history"] = [reading.merging(["humidity": 250]) { $1 }] })
  #expect(try refuses { $0["remindAfterDays"] = Int.max })

  // A reading saved while the clock was wrong is dropped, and the rest kept.
  var wrong = try JSONSerialization.jsonObject(with: data) as! [String: Any]
  var list = wrong["rooms"] as! [[String: Any]]
  list[0]["latest"] = reading.merging(["time": 9e9]) { $1 }
  list[0]["history"] = [reading, reading.merging(["time": 9e9]) { $1 }]
  wrong["rooms"] = list
  let kept = try Backup.read(JSONSerialization.data(withJSONObject: wrong), now: midnight)
  #expect(kept.rooms[0].history.count == 1 && kept.rooms[0].latest == kept.rooms[0].history[0])
  #expect(kept.history[0].hours.count == 1)
  // Live readings are heard straight after a restore, whatever the clock had said,
  // and an edited battery count can't overflow.
  list[0]["latest"] = reading.merging(["time": midnight.timeIntervalSinceReferenceDate + 82800]) {
    $1
  }
  list[0]["battery"] = ["level": "Good", "since": 0, "candidate": "Low", "count": Int.max]
  wrong["rooms"] = list
  var heard = try Backup.read(
    JSONSerialization.data(withJSONObject: wrong), now: midnight
  ).rooms[0]
  let live = Sample(
    time: midnight.addingTimeInterval(60), celsius: 15, humidity: 50, battery: "Low")
  heard.receive(live)
  #expect(heard.latest == live && heard.battery?.level == "Good")
  let event: [String: Any] = [
    "kind": "cold", "start": 0, "end": 3600, "hours": Int.max, "extreme": 1,
  ]
  #expect(try refuses { $0["dismissed"] = [event] })
  #expect(try !refuses { $0["dismissed"] = [event.merging(["hours": 1]) { $1 }] })
  // Reminders turned off stay off.
  var quiet = Room(id: room.id, name: "TP350S", sample: sample(midnight, 15, 50))
  quiet.remindAfterDays = 0
  var loud = quiet
  loud.remindAfterDays = 3
  quiet.merge(loud, now: midnight)
  #expect(!quiet.reminds && loud.reminds)

  try archive.remove(room.id)
  #expect(archive.rooms[room.id] == nil)
  #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func widgetSnapshotStaysSmallAndCompatible() throws {
  var room = Room(id: UUID(), name: "TP350S", sample: sample(midnight, 15, 50))
  room.fillGaps(
    (1...1439).map { sample(midnight.addingTimeInterval(Double(-60 * $0)), 15, 50) }, now: midnight)
  let data = try JSONEncoder().encode(Snapshot(room: room, fahrenheit: true))
  let trail = try #require(try JSONDecoder().decode(Snapshot.self, from: data).trail)
  #expect((48...49).contains(trail.count) && Set(trail.map(\.segment)).count == 1)
  #expect(data.count < 10_000)
  let old = """
    {"title":"TP350S","fahrenheit":true,
    "reading":{"time":0,"celsius":20,"humidity":45,"battery":"Good"}}
    """
  #expect(try JSONDecoder().decode(Snapshot.self, from: Data(old.utf8)).trail == nil)
}

@Test func touchFindsTheNearestPoint() {
  let points = Trend.points(
    (0..<10).map { sample(midnight.addingTimeInterval(Double($0 * 60)), 15, 50) }, from: midnight,
    bucket: 60)
  #expect(
    Trend.nearest(points, at: \.time, to: midnight.addingTimeInterval(200), within: 60)?.time
      == midnight.addingTimeInterval(180))
  #expect(
    Trend.nearest(points, at: \.time, to: midnight.addingTimeInterval(5000), within: 60) == nil)
}
