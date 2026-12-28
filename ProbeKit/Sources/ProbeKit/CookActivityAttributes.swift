#if os(iOS)
import ActivityKit
import Foundation

/// What the Lock Screen and Dynamic Island show. Shared by the app and the widget extension.
public struct CookActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var meatCelsius: Double
        public var ambientCelsius: Double
        public var targetCelsius: Double
        public var unit: TemperatureUnit
        public var lastReading: Date
        public var isTargetReached: Bool

        public init(
            meatCelsius: Double,
            ambientCelsius: Double,
            targetCelsius: Double,
            unit: TemperatureUnit,
            lastReading: Date,
            isTargetReached: Bool
        ) {
            self.meatCelsius = meatCelsius
            self.ambientCelsius = ambientCelsius
            self.targetCelsius = targetCelsius
            self.unit = unit
            self.lastReading = lastReading
            self.isTargetReached = isTargetReached
        }
    }

    public var startedAt: Date

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }
}
#endif
