import Foundation
import Testing
@testable import ProbeKit

struct TemperatureUnitTests {
    @Test func everyFahrenheitTargetSurvivesStorageInCelsius() {
        for degrees in 14...572 {
            let celsius = TemperatureUnit.fahrenheit.celsius(fromDegrees: degrees)
            #expect(TemperatureUnit.fahrenheit.degrees(fromCelsius: celsius) == degrees)
        }
    }

    @Test func formats() {
        #expect(TemperatureUnit.fahrenheit.long(74) == "165°F")
        #expect(TemperatureUnit.celsius.short(74) == "74°")
    }

    @Test func followsTheLocale() {
        #expect(TemperatureUnit.preferred(for: Locale(identifier: "en_US")) == .fahrenheit)
        #expect(TemperatureUnit.preferred(for: Locale(identifier: "pt_PT")) == .celsius)
    }
}

struct TargetAlarmTests {
    private func alarm(fahrenheit: Int) -> TargetAlarm {
        TargetAlarm(targetCelsius: TemperatureUnit.fahrenheit.celsius(fromDegrees: fahrenheit))
    }

    @Test func firesOnceAtTheTarget() {
        var alarm = alarm(fahrenheit: 165)
        let fired = [70.0, 73, 74, 74, 75, 80].map { alarm.shouldFire(meatCelsius: $0, unit: .fahrenheit) }
        #expect(fired == [false, false, true, false, false, false])
    }

    /// 71 °C is 159.8 °F, which the screen shows as 160.
    @Test func neverStaysSilentWhileShowingTheTarget() {
        for degrees in 100...210 {
            for celsius in 30...100 {
                var alarm = alarm(fahrenheit: degrees)
                let shown = TemperatureUnit.fahrenheit.degrees(fromCelsius: Double(celsius))
                let fired = alarm.shouldFire(meatCelsius: Double(celsius), unit: .fahrenheit)
                #expect(fired == (shown >= degrees))
            }
        }
    }

    @Test func doesNotRepeatWhenTheReadingFlickers() {
        var alarm = alarm(fahrenheit: 145)
        let fired = [63.0, 62, 63, 62, 63].map { alarm.shouldFire(meatCelsius: $0, unit: .fahrenheit) }
        #expect(fired == [true, false, false, false, false])
    }

    @Test func rearmsForTheNextPieceOfMeat() {
        var alarm = alarm(fahrenheit: 145)
        let fired = [63.0, 20, 40, 63].map { alarm.shouldFire(meatCelsius: $0, unit: .fahrenheit) }
        #expect(fired == [true, false, false, true])
    }

    @Test func rearmsWhenTheTargetChanges() {
        var alarm = alarm(fahrenheit: 145)
        let atFirstTarget = alarm.shouldFire(meatCelsius: 63, unit: .fahrenheit)
        alarm.setTarget(celsius: 70)
        let belowSecondTarget = alarm.shouldFire(meatCelsius: 69, unit: .fahrenheit)
        let atSecondTarget = alarm.shouldFire(meatCelsius: 70, unit: .fahrenheit)
        #expect([atFirstTarget, belowSecondTarget, atSecondTarget] == [true, false, true])
    }

    @Test func firesWhenReadingsSkipPastTheTarget() {
        var alarm = alarm(fahrenheit: 145)
        let fired = [40.0, 90].map { alarm.shouldFire(meatCelsius: $0, unit: .fahrenheit) }
        #expect(fired == [false, true])
    }
}

struct ReadingHistoryTests {
    private func reading(at seconds: TimeInterval) -> ProbeReading {
        ProbeReading(date: Date(timeIntervalSince1970: seconds), meatCelsius: 50, ambientCelsius: 120, batteryPercent: 90)
    }

    @Test func thinsOutLongCooksButKeepsTheStart() throws {
        var history = ReadingHistory(spacing: 5, limit: 600)
        let day = 24 * 60 * 60
        for second in 0..<day { history.append(reading(at: TimeInterval(second))) }
        #expect(history.readings.count <= 600)
        #expect(history.readings.count > 200)
        #expect(history.readings.first?.date == Date(timeIntervalSince1970: 0))
        let last = try #require(history.readings.last)
        #expect(Double(day) - last.date.timeIntervalSince1970 < 400)
    }

    @Test func freshness() {
        let start = Date(timeIntervalSince1970: 0)
        #expect(SignalFreshness(lastReading: start, now: start.addingTimeInterval(5)) == .live)
        #expect(SignalFreshness(lastReading: start, now: start.addingTimeInterval(60)) == .delayed)
        #expect(SignalFreshness(lastReading: start, now: start.addingTimeInterval(120)) == .lost)
    }

    @Test func simulatedCookReachesPoultryTemperatureThroughTheRealDecoder() {
        var alarm = TargetAlarm(targetCelsius: TemperatureUnit.fahrenheit.celsius(fromDegrees: 165))
        let firstFire = (0..<300).first { second in
            let frame = SimulatedCook.manufacturerRecord(elapsed: TimeInterval(second))
            guard let broadcast = ProbeBroadcast(manufacturerRecord: frame), broadcast.isPlausible else { return false }
            return alarm.shouldFire(meatCelsius: broadcast.meatCelsius, unit: .fahrenheit)
        }
        #expect(firstFire.map { (90...150).contains($0) } == true)
    }
}

struct CookRecordTests {
    private let startedAt = Date(timeIntervalSinceReferenceDate: 820_000_000.123)
    private let target = TemperatureUnit.fahrenheit.celsius(fromDegrees: 145)

    /// Saves a cook whose alarm has fired at 63 °C, then loads it.
    private func relaunch(isAlarmActive: Bool, startedAt loadedStart: Date? = nil) throws -> CookRecord? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "cook.json")
        var history = ReadingHistory()
        var alarm = TargetAlarm(targetCelsius: target)
        for (index, meat) in [60.0, 62, 63].enumerated() {
            let date = startedAt.addingTimeInterval(TimeInterval(index * 10))
            history.append(ProbeReading(date: date, meatCelsius: meat, ambientCelsius: 120, batteryPercent: 90))
            _ = alarm.shouldFire(meatCelsius: meat, unit: .fahrenheit)
        }
        try CookRecord(startedAt: startedAt, history: history, alarm: alarm, isAlarmActive: isAlarmActive).save(to: url)
        return CookRecord.load(from: url, startedAt: loadedStart ?? startedAt)
    }

    @Test func keepsTheChart() throws {
        let record = try #require(try relaunch(isAlarmActive: false))
        #expect(record.history.readings.map(\.meatCelsius) == [60, 62, 63])
    }

    @Test func aStoppedAlarmStaysQuiet() throws {
        var alarm = try #require(try relaunch(isAlarmActive: false)).resumedAlarm(targetCelsius: target)
        let fired = alarm.shouldFire(meatCelsius: 64, unit: .fahrenheit)
        #expect(!fired)
    }

    @Test func anAlarmNobodyStoppedSoundsAgain() throws {
        var alarm = try #require(try relaunch(isAlarmActive: true)).resumedAlarm(targetCelsius: target)
        let fired = alarm.shouldFire(meatCelsius: 64, unit: .fahrenheit)
        #expect(fired)
    }

    @Test func aNewTargetStillSounds() throws {
        var alarm = try #require(try relaunch(isAlarmActive: false)).resumedAlarm(targetCelsius: 70)
        let fired = [64.0, 70].map { alarm.shouldFire(meatCelsius: $0, unit: .fahrenheit) }
        #expect(fired == [false, true])
    }

    @Test func ignoresAnotherCook() throws {
        #expect(try relaunch(isAlarmActive: false, startedAt: startedAt.addingTimeInterval(60)) == nil)
    }
}
