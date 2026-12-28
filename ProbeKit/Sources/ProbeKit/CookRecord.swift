import Foundation

/// A running cook, saved so that a relaunch can pick it up with its chart and alarm intact.
public struct CookRecord: Codable, Sendable {
    public let startedAt: Date
    public let history: ReadingHistory
    public let alarm: TargetAlarm
    /// Whether the alarm was still going, because nobody had stopped it.
    public let isAlarmActive: Bool

    public init(startedAt: Date, history: ReadingHistory, alarm: TargetAlarm, isAlarmActive: Bool) {
        self.startedAt = startedAt
        self.history = history
        self.alarm = alarm
        self.isAlarmActive = isAlarmActive
    }

    /// The alarm to carry on with. One that nobody stopped goes off again at the next reading.
    public func resumedAlarm(targetCelsius: Double) -> TargetAlarm {
        var alarm = alarm
        alarm.setTarget(celsius: targetCelsius)
        if isAlarmActive { alarm.reset() }
        return alarm
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    /// Returns nil if there is no saved cook, or if it's a different one.
    public static func load(from url: URL, startedAt: Date) -> CookRecord? {
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(CookRecord.self, from: data),
              abs(record.startedAt.timeIntervalSince(startedAt)) < 1
        else { return nil }
        return record
    }
}
