import ProbeKit
import SwiftUI

struct TemperatureDial: View {
    @Environment(CookModel.self) private var model
    let reading: ProbeReading
    let freshness: SignalFreshness

    var body: some View {
        ZStack {
            arc(to: 1).stroke(.quaternary, style: stroke)
            arc(to: progress).stroke(tint, style: stroke)
                .animation(.smooth, value: progress)
            VStack(spacing: 4) {
                Text(model.unit.short(reading.meatCelsius))
                    .font(.system(size: 96, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: reading.meatCelsius))
                    .animation(.smooth, value: reading.meatCelsius)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(caption)
                    .font(.headline)
                    .foregroundStyle(freshness == .lost ? Color.orange : Color.secondary)
            }
            .opacity(freshness == .lost ? 0.5 : 1)
            .padding(40)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 340)
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Meat temperature")
        .accessibilityValue("\(model.unit.long(reading.meatCelsius)), \(caption)")
    }

    private let stroke = StrokeStyle(lineWidth: 18, lineCap: .round)

    /// Three quarters of a circle, open at the bottom.
    private func arc(to fraction: Double) -> some Shape {
        Circle()
            .trim(from: 0, to: 0.75 * fraction)
            .rotation(.degrees(135))
    }

    /// Fills up from refrigerator temperature to the target.
    private var progress: Double {
        let start = 4.0
        let span = max(1, model.settings.targetCelsius - start)
        return min(max((reading.meatCelsius - start) / span, 0.001), 1)
    }

    private var remaining: Int {
        model.unit.degrees(fromCelsius: model.settings.targetCelsius)
            - model.unit.degrees(fromCelsius: reading.meatCelsius)
    }

    private var caption: String {
        if freshness == .lost { return "Signal lost" }
        return remaining > 0 ? "\(remaining)° to go" : "Target reached"
    }

    private var tint: Color {
        if freshness == .lost { return .gray }
        return remaining > 0 ? .orange : .red
    }
}
