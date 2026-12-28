import Foundation

/// A made-up roast, so the app can be tried in the Simulator, which has no Bluetooth.
/// It passes real frames through the real decoder. The meat reaches 165 °F in about two minutes.
public enum SimulatedCook {
    public static func manufacturerRecord(elapsed: TimeInterval) -> [UInt8] {
        let meat = 5 + 85 * (1 - exp(-elapsed / 70))
        let ambient = 120 + 6 * sin(elapsed / 9)
        return frame(meatCelsius: Int(meat), batteryRaw: 2500, ambientCelsius: Int(ambient))
    }

    static func frame(meatCelsius: Int, batteryRaw: UInt16, ambientCelsius: Int) -> [UInt8] {
        let values = [UInt16(meatCelsius + 30), batteryRaw, UInt16(ambientCelsius + 30)]
        return [0] + values.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
    }
}
