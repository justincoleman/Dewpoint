import Foundation

/// Decides when the target alarm goes off. It fires once, then stays quiet until the meat
/// falls clearly below the target again or the target changes.
public struct TargetAlarm: Codable, Equatable, Sendable {
    public private(set) var targetCelsius: Double
    public private(set) var hasFired = false

    /// How far the meat has to fall before the alarm can fire again.
    static let rearmDropCelsius = 3.0

    public init(targetCelsius: Double) {
        self.targetCelsius = targetCelsius
    }

    public mutating func setTarget(celsius: Double) {
        guard celsius != targetCelsius else { return }
        targetCelsius = celsius
        hasFired = false
    }

    public mutating func reset() {
        hasFired = false
    }

    /// Returns true when the alarm should start now.
    ///
    /// The comparison uses the rounded numbers on screen, so the alarm never stays silent
    /// while the app shows the target temperature.
    public mutating func shouldFire(meatCelsius: Double, unit: TemperatureUnit) -> Bool {
        let isAtTarget = unit.degrees(fromCelsius: meatCelsius) >= unit.degrees(fromCelsius: targetCelsius)
        if hasFired {
            if meatCelsius < targetCelsius - Self.rearmDropCelsius { hasFired = false }
            return false
        }
        hasFired = isAtTarget
        return isAtTarget
    }
}
