import Foundation
import Testing
@testable import ProbeKit

struct CookSnapshotTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func reading(at seconds: TimeInterval, meat: Double = 50) -> ProbeReading {
        ProbeReading(date: start + seconds, meatCelsius: meat, ambientCelsius: 120, batteryPercent: 80)
    }

    private func snapshot(latest: ProbeReading?, history: [ProbeReading] = [], target: Int = 145) -> CookSnapshot {
        CookSnapshot(
            startedAt: start,
            targetCelsius: TemperatureUnit.fahrenheit.celsius(fromDegrees: target),
            unit: .fahrenheit,
            latest: latest,
            history: history
        )
    }

    @Test func goesStaleThenExpires() {
        let snapshot = snapshot(latest: reading(at: 60))
        let stale = start + 60 + CookSnapshot.staleAfter
        let expiry = start + CookSnapshot.expiresAfter
        #expect(snapshot.phase(at: start + 60) == .current)
        #expect(snapshot.phase(at: stale - 1) == .current)
        #expect(snapshot.phase(at: stale) == .stale)
        #expect(snapshot.phase(at: expiry) == .expired)
        #expect(snapshot.phaseChanges(after: start + 60) == [stale, expiry])
        #expect(snapshot.phaseChanges(after: stale) == [expiry])
        #expect(snapshot.phaseChanges(after: expiry).isEmpty)
    }

    @Test func waitsForTheFirstReading() {
        let snapshot = snapshot(latest: nil)
        #expect(snapshot.phase(at: start) == .waiting)
        #expect(snapshot.phaseChanges(after: start) == [start + CookSnapshot.expiresAfter])
        #expect(snapshot.degreesToGo == nil)
        #expect(!snapshot.isTargetReached)
    }

    /// 71 °C is 159.8 °F, which shows as 160.
    @Test func agreesWithTheAlarmAboutTheTarget() {
        #expect(snapshot(latest: reading(at: 0, meat: 71), target: 160).isTargetReached)
        #expect(snapshot(latest: reading(at: 0, meat: 71), target: 161).degreesToGo == 1)
        #expect(snapshot(latest: reading(at: 0, meat: 90), target: 160).degreesToGo == 0)
    }

    @Test func progressStaysInRange() {
        #expect(CookSnapshot.progress(meatCelsius: -10, targetCelsius: 60) == 0)
        #expect(CookSnapshot.progress(meatCelsius: 32, targetCelsius: 60) == 0.5)
        #expect(CookSnapshot.progress(meatCelsius: 90, targetCelsius: 60) == 1)
        #expect(CookSnapshot.progress(meatCelsius: 0, targetCelsius: -20) == 0)
    }

    @Test func thinsTheChartButKeepsBothEnds() {
        let history = (0..<599).map { reading(at: Double($0) * 5) }
        let chart = snapshot(latest: history.last, history: history).chart
        #expect(chart.count == 60)
        #expect(chart.first == history.first)
        #expect(chart.last == history.last)
        #expect(Set(chart.map(\.date)).count == 60)
        #expect(snapshot(latest: nil, history: Array(history.prefix(3))).chart.count == 3)
    }

    @Test func survivesSaving() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(CookSnapshot.load(from: url) == nil)
        let snapshot = snapshot(latest: reading(at: 5), history: [reading(at: 0), reading(at: 5)])
        try snapshot.save(to: url)
        #expect(CookSnapshot.load(from: url) == snapshot)
    }
}
