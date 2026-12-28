import Charts
import ProbeKit
import SwiftUI

struct HistoryChart: View {
    let readings: [ProbeReading]
    let targetCelsius: Double
    let unit: TemperatureUnit

    var body: some View {
        Chart {
            ForEach(readings, id: \.date) { reading in
                LineMark(
                    x: .value("Time", reading.date),
                    y: .value("Temperature", unit.degrees(fromCelsius: reading.meatCelsius)),
                    series: .value("Sensor", "Meat")
                )
                .foregroundStyle(by: .value("Sensor", "Meat"))
            }
            ForEach(readings, id: \.date) { reading in
                LineMark(
                    x: .value("Time", reading.date),
                    y: .value("Temperature", unit.degrees(fromCelsius: reading.ambientCelsius)),
                    series: .value("Sensor", "Ambient")
                )
                .foregroundStyle(by: .value("Sensor", "Ambient"))
            }
            RuleMark(y: .value("Target", unit.degrees(fromCelsius: targetCelsius)))
                .foregroundStyle(.red)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
        }
        .chartForegroundStyleScale(["Meat": Color.orange, "Ambient": Color.gray])
        .frame(height: 220)
        .accessibilityLabel("Temperature over time")
    }
}
