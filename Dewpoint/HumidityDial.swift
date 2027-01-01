import ProbeKit
import SwiftUI

/// A glass filled to the room's humidity, ringed by the dry, comfortable and damp zones.
struct HumidityDial: View {
  let sample: Sample
  let isLive: Bool
  /// Percentage points since three hours ago.
  var change: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var comfort: Comfort { Comfort(humidity: sample.humidity) }
  /// A single percent is within the sensor's own noise.
  private var trend: Int? { change.flatMap { abs($0) >= 2 ? $0 : nil } }
  private var level: Double { Double(sample.humidity) / 100 }

  var body: some View {
    GeometryReader { proxy in
      let size = min(proxy.size.width, proxy.size.height)
      let ring = size * 0.055
      ZStack {
        glass.padding(ring * 2.1)
        ZoneRing(current: comfort, lineWidth: ring)
        // The drop points at the ring from just inside it.
        Drop()
          .fill(Theme.zone(comfort))
          .overlay { Drop().stroke(.white.opacity(0.85), lineWidth: size * 0.006) }
          .frame(width: size * 0.062, height: size * 0.088)
          .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
          .offset(y: -(size / 2 - ring * 2.05))
          .rotationEffect(.degrees(ZoneRing.degrees(level) + 90))
        reading(size)
      }
      .frame(width: size, height: size)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .saturation(isLive ? 1 : 0.25)
      .opacity(isLive ? 1 : 0.75)
    }
    .aspectRatio(1, contentMode: .fit)
    .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: sample.humidity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Relative humidity")
    .accessibilityValue(
      "\(sample.humidity) percent, \(comfort.rawValue.lowercased())"
        + (trend.map { ", \($0 > 0 ? "up" : "down") \(abs($0)) percent in 3 hours" } ?? ""))
  }

  private var glass: some View {
    ZStack {
      Circle().fill(Theme.glassFace)
        .shadow(color: Theme.glassShadow, radius: 20, y: 12)
      Water(level: level).fill(Theme.water)
        .overlay { Water(level: level, surfaceOnly: true).stroke(Theme.surface, lineWidth: 2) }
        .clipShape(.circle)
      Circle().strokeBorder(Theme.glassEdge, lineWidth: 1.5)
    }
  }

  private func reading(_ size: CGFloat) -> some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: size * 0.008) {
        Text("\(sample.humidity)")
          .font(.system(size: size * 0.27, weight: .semibold, design: .rounded))
          .contentTransition(.numericText(value: Double(sample.humidity)))
        Text("%").font(.system(size: size * 0.13, weight: .semibold, design: .rounded))
      }
      .monospacedDigit()
      Text(comfort.rawValue)
        .font(.system(size: size * 0.062, weight: .semibold, design: .rounded))
      if let trend {
        Label(
          "\(abs(trend))% in 3 hours",
          systemImage: trend > 0 ? "arrow.up.right" : "arrow.down.right"
        )
        .font(.system(size: size * 0.044, weight: .medium, design: .rounded))
        .opacity(0.8)
        .padding(.top, size * 0.015)
      }
    }
    .lineLimit(1)
    .foregroundStyle(.primary)
  }
}

/// Three quarters of a circle, open at the bottom, split where the zones change.
private struct ZoneRing: View {
  let current: Comfort
  let lineWidth: CGFloat

  static func degrees(_ level: Double) -> Double { 135 + 270 * min(max(level, 0), 1) }

  var body: some View {
    ZStack {
      ForEach(Comfort.allCases, id: \.self) { zone in
        // Room for the round ends, except at the outer ends of the scale.
        let from = zone.humidity.lowerBound / 100 + (zone == .dry ? 0 : 0.02)
        let to = zone.humidity.upperBound / 100 - (zone == .damp ? 0 : 0.02)
        Circle()
          .inset(by: lineWidth / 2)
          .trim(from: 0.75 * from, to: 0.75 * to)
          .rotation(.degrees(135))
          .stroke(
            Theme.zone(zone).opacity(zone == current ? 1 : 0.28),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
      }
    }
  }
}

/// Water with one slow wave across its surface, like the drop in the app icon.
private struct Water: Shape {
  var level: Double
  var surfaceOnly = false

  var animatableData: Double {
    get { level }
    set { level = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let middle = rect.maxY - rect.height * level
    let height = rect.height * 0.028
    var path = Path()
    for step in 0...60 {
      let part = Double(step) / 60
      let point = CGPoint(
        x: rect.minX + rect.width * part, y: middle + height * sin((part * 2 - 0.15) * .pi))
      if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    if !surfaceOnly {
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      path.closeSubpath()
    }
    return path
  }
}

/// A dew drop with its point at the top.
private struct Drop: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = rect.width / 2
    let center = CGPoint(x: rect.midX, y: rect.maxY - radius)
    var path = Path()
    path.move(to: CGPoint(x: rect.midX, y: rect.minY))
    path.addQuadCurve(
      to: CGPoint(x: rect.maxX, y: center.y),
      control: CGPoint(x: rect.midX + radius * 0.35, y: rect.minY + rect.height * 0.32))
    path.addArc(
      center: center, radius: radius, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
    path.addQuadCurve(
      to: CGPoint(x: rect.midX, y: rect.minY),
      control: CGPoint(x: rect.midX - radius * 0.35, y: rect.minY + rect.height * 0.32))
    path.closeSubpath()
    return path
  }
}
