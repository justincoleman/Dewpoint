import Foundation

/// What the Home Screen and Lock Screen widgets know about the running cook. The app writes
/// it to the App Group, because widgets can't read the app's own files or use Bluetooth.
public struct CookSnapshot: Codable, Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// The cook is running, but nothing has been heard from the thermometer yet.
        case waiting
        case current
        /// The last reading is too old to be taken for the temperature right now.
        case stale
        /// Left running for so long that it was forgotten.
        case expired
    }

    /// Longer than in the app, because iOS limits how often widgets refresh in the background.
    public static let staleAfter: TimeInterval = 15 * 60
    public static let expiresAfter: TimeInterval = 24 * 60 * 60

    public let startedAt: Date
    public let targetCelsius: Double
    public let unit: TemperatureUnit
    public let latest: ProbeReading?
    /// The whole cook, thinned out to what a small chart can show.
    public let chart: [ProbeReading]

    public init(
        startedAt: Date,
        targetCelsius: Double,
        unit: TemperatureUnit,
        latest: ProbeReading?,
        history: [ProbeReading],
        chartLimit: Int = 60
    ) {
        self.startedAt = startedAt
        self.targetCelsius = targetCelsius
        self.unit = unit
        self.latest = latest
        chart = Self.thinned(history, limit: chartLimit)
    }

    /// Evenly spaced, and always with the first and the last reading.
    static func thinned(_ readings: [ProbeReading], limit: Int) -> [ProbeReading] {
        guard limit > 1, readings.count > limit else { return readings }
        let step = Double(readings.count - 1) / Double(limit - 1)
        return (0..<limit).map { readings[Int((Double($0) * step).rounded())] }
    }

    // MARK: Over time

    public func phase(at now: Date) -> Phase {
        if now >= startedAt.addingTimeInterval(Self.expiresAfter) { return .expired }
        guard let latest else { return .waiting }
        return now >= latest.date.addingTimeInterval(Self.staleAfter) ? .stale : .current
    }

    /// When the phase changes by itself, so a widget can plan for it without the app running.
    public func phaseChanges(after now: Date) -> [Date] {
        let expiry = startedAt.addingTimeInterval(Self.expiresAfter)
        let stale = latest?.date.addingTimeInterval(Self.staleAfter)
        return [stale, expiry].compactMap { $0 }.filter { $0 > now && $0 <= expiry }.sorted()
    }

    // MARK: Progress

    /// Compares the rounded numbers on screen, like the alarm does. Zero once the target is reached.
    public var degreesToGo: Int? {
        guard let latest else { return nil }
        return max(0, unit.degrees(fromCelsius: targetCelsius) - unit.degrees(fromCelsius: latest.meatCelsius))
    }

    public var isTargetReached: Bool { degreesToGo == 0 }

    /// From refrigerator temperature to the target, from 0 to 1.
    public var progress: Double {
        guard let latest else { return 0 }
        return Self.progress(meatCelsius: latest.meatCelsius, targetCelsius: targetCelsius)
    }

    public static func progress(meatCelsius: Double, targetCelsius: Double) -> Double {
        let start = 4.0
        return min(max((meatCelsius - start) / max(1, targetCelsius - start), 0), 1)
    }

    // MARK: Storage

    /// Has to match the App Group in both entitlements files.
    public static let appGroup = "group.birchtree.MeatProbe"

    /// Nil if the app is signed without the App Group.
    public static var sharedURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "cook-snapshot.json")
    }

    public func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    public static func load(from url: URL) -> CookSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CookSnapshot.self, from: data)
    }
}
