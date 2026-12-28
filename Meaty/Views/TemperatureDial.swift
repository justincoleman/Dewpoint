import ProbeKit
import SwiftUI

/// The gauge from the app icon: a navy scale that ends in a red-hot stretch, and a needle.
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
            ZStack {
                segment(0, Self.scaleEnd).stroke(scaleStyle.opacity(0.14), style: stroke)
                segment(Self.heatStart, 1).stroke(heatStyle.opacity(0.3), style: stroke)
                segment(0, min(progress, Self.scaleEnd)).stroke(scaleStyle, style: stroke)
                segment(Self.heatStart, max(progress, Self.heatStart)).stroke(heatStyle, style: stroke)
                Needle()
                    .fill(isLost ? AnyShapeStyle(Color.gray) : AnyShapeStyle(Theme.needle))
                    .overlay { NeedlePin().fill(.white) }
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .rotationEffect(.degrees(270 * progress - 135))
            }
            .animation(.smooth, value: progress)
            .padding(24)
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

    private let stroke = StrokeStyle(lineWidth: 18, lineCap: .round)

    /// Where the navy scale stops and the hot stretch starts, as on the icon.
    private static let scaleEnd = 0.53
    private static let heatStart = 0.6

    /// Part of three quarters of a circle, open at the bottom.
    private func segment(_ from: Double, _ to: Double) -> some Shape {
        Circle()
            .trim(from: 0.75 * from, to: 0.75 * to)
            .rotation(.degrees(135))
    }

    private var isLost: Bool { freshness == .lost }

    private var scaleStyle: AnyShapeStyle {
        isLost ? AnyShapeStyle(Color.gray) : AnyShapeStyle(Theme.scale)
    }

    private var heatStyle: AnyShapeStyle {
        if isLost { return AnyShapeStyle(Color.gray) }
        return AnyShapeStyle(AngularGradient(
            stops: [.init(color: Theme.amber, location: Self.heatStart), .init(color: Theme.hot, location: 1)],
            center: .center,
            startAngle: .degrees(135),
            endAngle: .degrees(405)
        ))
    }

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

/// A short pointer just inside the scale. Drawn pointing up, then turned.
private struct Needle: Shape {
    static let tipInset = 15.0
    static let length = 28.0
    static let halfWidth = 7.0

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let tip = rect.midY - radius + Self.tipInset
        let base = tip + Self.length
        let x = rect.midX
        var path = Path()
        path.move(to: CGPoint(x: x - Self.halfWidth, y: base))
        path.addLine(to: CGPoint(x: x - 1.5, y: tip + 2))
        path.addQuadCurve(to: CGPoint(x: x + 1.5, y: tip + 2), control: CGPoint(x: x, y: tip - 1))
        path.addLine(to: CGPoint(x: x + Self.halfWidth, y: base))
        path.addArc(center: CGPoint(x: x, y: base), radius: Self.halfWidth,
                    startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.closeSubpath()
        return path
    }
}

private struct NeedlePin: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY - radius + Needle.tipInset + Needle.length)
        return Path(ellipseIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5))
    }
}
