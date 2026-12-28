import SwiftUI

/// The gauge from the app icon: a navy scale that ends in a red-hot stretch, and a needle.
/// Shared by the dial in the app, the widgets and the Live Activity.
struct GaugeArc: View {
    enum NeedleStyle {
        /// A short pointer just inside the scale, which leaves the middle free for a number.
        case pointer
        /// From the middle, as on the icon.
        case full
    }

    /// From 0 to 1.
    var progress: Double
    var lineWidth: Double
    /// Nil leaves the needle out, where there's no room for it beside a number.
    var needle: NeedleStyle? = .pointer
    /// Gray, for a reading that can't be trusted.
    var isMuted = false
    /// One color, for the Lock Screen and tinted Home Screens, which only keep the shapes.
    var isMonochrome = false

    var body: some View {
        ZStack {
            segment(0, Self.scaleEnd).stroke(scaleStyle.opacity(isMonochrome ? 0.3 : 0.14), style: stroke)
            segment(Self.heatStart, 1).stroke(heatStyle.opacity(0.3), style: stroke)
            segment(0, min(progress, Self.scaleEnd)).stroke(scaleStyle, style: stroke)
            segment(Self.heatStart, max(progress, Self.heatStart)).stroke(heatStyle, style: stroke)
            if let needle {
                Needle(style: needle, lineWidth: lineWidth)
                    .fill(needleStyle)
                    .overlay {
                        if !isMonochrome { NeedlePin(style: needle, lineWidth: lineWidth).fill(.white) }
                    }
                    .shadow(color: .black.opacity(isMonochrome ? 0 : 0.2), radius: lineWidth / 9, y: lineWidth / 18)
                    .rotationEffect(.degrees(270 * progress - 135))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Where the navy scale stops and the hot stretch starts, as on the icon.
    private static let scaleEnd = 0.53
    private static let heatStart = 0.6

    private var stroke: StrokeStyle { StrokeStyle(lineWidth: lineWidth, lineCap: .round) }

    /// Part of three quarters of a circle, open at the bottom.
    private func segment(_ from: Double, _ to: Double) -> some Shape {
        Circle()
            .inset(by: lineWidth / 2)
            .trim(from: 0.75 * from, to: 0.75 * to)
            .rotation(.degrees(135))
    }

    private var flatStyle: AnyShapeStyle? {
        if isMonochrome { return AnyShapeStyle(.primary) }
        return isMuted ? AnyShapeStyle(Color.gray) : nil
    }

    private var scaleStyle: AnyShapeStyle { flatStyle ?? AnyShapeStyle(Theme.scale) }
    private var needleStyle: AnyShapeStyle { flatStyle ?? AnyShapeStyle(Theme.needle) }

    private var heatStyle: AnyShapeStyle {
        flatStyle ?? AnyShapeStyle(AngularGradient(
            stops: [.init(color: Theme.amber, location: Self.heatStart), .init(color: Theme.hot, location: 1)],
            center: .center,
            startAngle: .degrees(135),
            endAngle: .degrees(405)
        ))
    }
}

/// Drawn pointing up, then turned. Sized from the scale's width, so it suits any gauge.
private struct Needle: Shape {
    let style: GaugeArc.NeedleStyle
    let lineWidth: Double

    /// The middle of the rounded end, the tip, and half the width at the rounded end.
    static func geometry(_ style: GaugeArc.NeedleStyle, lineWidth: Double, in rect: CGRect) -> (base: CGPoint, tip: Double, halfWidth: Double) {
        let radius = min(rect.width, rect.height) / 2
        let tip = rect.midY - radius + lineWidth * 1.33
        switch style {
        case .pointer:
            return (CGPoint(x: rect.midX, y: tip + lineWidth * 1.55), tip, lineWidth * 0.39)
        case .full:
            return (CGPoint(x: rect.midX, y: rect.midY), tip, radius * 0.2)
        }
    }

    func path(in rect: CGRect) -> Path {
        let (base, tip, halfWidth) = Self.geometry(style, lineWidth: lineWidth, in: rect)
        let point = halfWidth * 0.2
        var path = Path()
        path.move(to: CGPoint(x: base.x - halfWidth, y: base.y))
        path.addLine(to: CGPoint(x: base.x - point, y: tip + point * 1.4))
        path.addQuadCurve(to: CGPoint(x: base.x + point, y: tip + point * 1.4), control: CGPoint(x: base.x, y: tip - point * 0.7))
        path.addLine(to: CGPoint(x: base.x + halfWidth, y: base.y))
        path.addArc(center: base, radius: halfWidth, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.closeSubpath()
        return path
    }
}

private struct NeedlePin: Shape {
    let style: GaugeArc.NeedleStyle
    let lineWidth: Double

    func path(in rect: CGRect) -> Path {
        let (base, _, halfWidth) = Needle.geometry(style, lineWidth: lineWidth, in: rect)
        let radius = halfWidth * 0.36
        return Path(ellipseIn: CGRect(x: base.x - radius, y: base.y - radius, width: radius * 2, height: radius * 2))
    }
}
