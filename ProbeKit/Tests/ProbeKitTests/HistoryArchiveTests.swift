import Foundation
import Testing

@testable import ProbeKit

private let id = UUID()

/// 2027-01-15 08:00 UTC, on the hour.
private let base = Date(timeIntervalSince1970: 1_800_000_000)

private func sample(_ minute: Int, _ humidity: Int = 50, _ celsius: Double = 20) -> Sample {
  Sample(
    time: base.addingTimeInterval(Double(minute) * 60), celsius: celsius, humidity: humidity,
    battery: "Good")
}

private func folder() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

@Test func archiveSummarizesHours() throws {
  var archive = HistoryArchive(directory: try folder())
  archive.add([sample(0, 40, -0.5), sample(1, 60, 1.5), sample(60, 55, 21)], to: id)
  let hours = try #require(archive.rooms[id])
  #expect(hours.map(\.count) == [2, 1])
  #expect(hours[0].time == base)
  #expect(hours[0].lowCelsius == -0.5 && hours[0].highCelsius == 1.5 && hours[0].celsius == 0.5)
  #expect(hours[0].lowHumidity == 40 && hours[0].highHumidity == 60 && hours[0].humidity == 50)
}

@Test func archiveKeepsFullerHours() throws {
  var archive = HistoryArchive(directory: try folder())
  let readings = [sample(0, 40), sample(1, 60), sample(2, 50)]
  archive.add(readings, to: id)
  archive.add(readings, to: id)
  #expect(archive.rooms[id]?.first?.count == 3)
  // Minute readings expire one by one; the finished hour must not shrink.
  archive.add([sample(2, 50)], to: id)
  #expect(archive.rooms[id]?.first?.lowHumidity == 40)
  // Filled gaps add detail, and older hours slot in ahead.
  archive.add(readings + [sample(3, 70), sample(-60, 30)], to: id)
  #expect(archive.rooms[id]?.map(\.count) == [1, 4])
  #expect(archive.rooms[id]?.last?.highHumidity == 70)
}

@Test func archiveOutlivesMinuteReadings() throws {
  let directory = try folder()
  var archive = HistoryArchive(directory: directory)
  var room = Room(id: id, name: "TP350S", sample: sample(0, 40))
  for minute in stride(from: 0, through: 3 * 1440, by: 10) {
    room.receive(sample(minute, 40 + minute / 1440))
    archive.add(room.history, to: id)
  }
  try archive.save()
  #expect(room.history.count == 145)
  var reopened = HistoryArchive(directory: directory)
  reopened.add([], to: id)
  #expect(reopened.rooms[id] == archive.rooms[id])
  #expect(reopened.rooms[id]?.count == 73)
  #expect(reopened.rooms[id]?.dropLast().allSatisfy { $0.count == 6 } == true)
  #expect(reopened.rooms[id]?.first?.humidity == 40)
}

@Test func archiveNeverReplacesUnreadableFile() throws {
  let directory = try folder()
  let file = directory.appending(path: "history-\(id.uuidString).json")
  try Data("not json".utf8).write(to: file)
  var archive = HistoryArchive(directory: directory)
  archive.add([sample(0)], to: id)
  try archive.save()
  #expect(archive.unreadable == [id])
  #expect(try Data(contentsOf: file) == Data("not json".utf8))
}

@Test func archiveRetriesFailedSave() throws {
  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  var archive = HistoryArchive(directory: directory)
  archive.add([sample(0)], to: id)
  #expect(throws: (any Error).self) { try archive.save() }
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  try archive.save()
  var reopened = HistoryArchive(directory: directory)
  reopened.add([], to: id)
  #expect(reopened.rooms[id]?.count == 1)
}

@Test func yearFitsInAMegabyte() throws {
  let directory = try folder()
  var archive = HistoryArchive(directory: directory)
  archive.add(
    (0..<8760).flatMap { hour in (0..<60).map { sample(hour * 60 + $0, 50, 21.7) } }, to: id)
  try archive.save()
  let size = try Data(contentsOf: directory.appending(path: "history-\(id.uuidString).json")).count
  #expect(size < 1_000_000)
}

@Test func hourlyLineBreaksAtMissingHours() throws {
  var archive = HistoryArchive(directory: try folder())
  archive.add([sample(0), sample(60), sample(240)], to: id)
  let points = Trend.points(archive.rooms[id] ?? [], from: base)
  #expect(points.map(\.segment) == [0, 0, 1])
  #expect(Trend.points(archive.rooms[id] ?? [], from: base.addingTimeInterval(3600)).count == 2)
}

@Test func rangesFollowLocalDays() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
  // The clocks go forward on 2027-03-14, so that local day is 23 hours long.
  let start = try #require(
    calendar.date(from: DateComponents(year: 2027, month: 3, day: 13)))
  var archive = HistoryArchive(directory: try folder())
  archive.add(
    (0..<71).map {
      Sample(
        time: start.addingTimeInterval(Double($0) * 3600), celsius: Double($0) / 10,
        humidity: $0, battery: "Good")
    }, to: id)
  let days = Trend.ranges(archive.rooms[id] ?? [], from: start, by: .day, calendar: calendar)
  #expect(days.map(\.lowHumidity) == [0, 24, 47])
  #expect(days.map(\.highHumidity) == [23, 46, 70])
  #expect(days.map { calendar.component(.day, from: $0.start) } == [13, 14, 15])
  #expect(days[0].highCelsius == 2.3)
  let weeks = Trend.ranges(
    archive.rooms[id] ?? [], from: start, by: .weekOfYear, calendar: calendar)
  #expect(weeks.count == 2)
}
