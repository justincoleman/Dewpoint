import Foundation

public enum TemperatureUnit: String, Codable, CaseIterable, Sendable {
    case fahrenheit
    case celsius

    public var symbol: String {
        switch self {
        case .fahrenheit: "°F"
        case .celsius: "°C"
        }
    }

    /// The whole number shown on screen. Alerts compare these same numbers.
    public func degrees(fromCelsius celsius: Double) -> Int {
        switch self {
        case .fahrenheit: Int((celsius * 9 / 5 + 32).rounded())
        case .celsius: Int(celsius.rounded())
        }
    }

    public func celsius(fromDegrees degrees: Int) -> Double {
        switch self {
        case .fahrenheit: (Double(degrees) - 32) * 5 / 9
        case .celsius: Double(degrees)
        }
    }

    /// "145°"
    public func short(_ celsius: Double) -> String {
        "\(degrees(fromCelsius: celsius))°"
    }

    /// "145°F"
    public func long(_ celsius: Double) -> String {
        "\(degrees(fromCelsius: celsius))\(symbol)"
    }

    public static func preferred(for locale: Locale) -> TemperatureUnit {
        locale.measurementSystem == .us ? .fahrenheit : .celsius
    }
}
