import ProbeKit
import SwiftUI

/// The icon's gauge on its cream face, with the temperature in the middle.
struct TemperatureDial: View {
    @Environment(CookModel.self) private var model
    let reading: ProbeReading
    let freshness: SignalFreshness

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.dialFace)
                .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .shadow(color: Theme.dialShadow, radius: 18, y: 10)
            GaugeArc(progress: progress, lineWidth: 18, isMuted: isLost)
                .animation(.smooth, value: progress)
                .padding(15)
            VStack(spacing: 2) {
                Text(model.unit.short(reading.meatCelsius))
                    .font(.system(size: 88, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: reading.meatCelsius))
                    .animation(.smooth, value: reading.meatCelsius)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(caption)
                    .font(.headline)
                    .foregroundStyle(captionStyle)
            }
            .opacity(isLost ? 0.5 : 1)
            .padding(72)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 340)
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Meat temperature")
        .accessibilityValue("\(model.unit.long(reading.meatCelsius)), \(caption)")
    }

    private var isLost: Bool { freshness == .lost }

    /// Fills up from refrigerator temperature to the target.
    private var progress: Double {
        max(0.001, CookSnapshot.progress(meatCelsius: reading.meatCelsius, targetCelsius: model.settings.targetCelsius))
    }

    private var remaining: Int {
        model.unit.degrees(fromCelsius: model.settings.targetCelsius)
            - model.unit.degrees(fromCelsius: reading.meatCelsius)
    }

    private var caption: String {
        if isLost { return "Signal lost" }
        return remaining > 0 ? "\(remaining)° to go" : "Target reached"
    }

    private var captionStyle: Color {
        if isLost { return .orange }
        return remaining > 0 ? .secondary : Theme.hot
    }
}
