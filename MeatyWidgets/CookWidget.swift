import Charts
import ProbeKit
import SwiftUI
import WidgetKit

struct CookWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CookWidget", provider: CookProvider()) { entry in
            CookWidgetView(entry: entry)
                .containerBackground(Theme.background, for: .widget)
        }
        .configurationDisplayName("Current Cook")
        .description("See how hot your meat is and how far it has to go.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: Timeline

nonisolated struct CookEntry: TimelineEntry {
    let date: Date
    /// Nil when no cook is running.
    let snapshot: CookSnapshot?

    var phase: CookSnapshot.Phase { snapshot?.phase(at: date) ?? .expired }
}

nonisolated struct CookProvider: TimelineProvider {
    func placeholder(in context: Context) -> CookEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (CookEntry) -> Void) {
        let entry = CookEntry(date: .now, snapshot: load())
        completion(context.isPreview && entry.phase == .expired ? .sample : entry)
    }

    /// The app reloads the widget when there's something new. This only plans for silence.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CookEntry>) -> Void) {
        let now = Date()
        let snapshot = load()
        let dates = [now] + (snapshot?.phaseChanges(after: now) ?? [])
        completion(Timeline(entries: dates.map { CookEntry(date: $0, snapshot: snapshot) }, policy: .never))
    }

    private func load() -> CookSnapshot? {
        CookSnapshot.sharedURL.flatMap(CookSnapshot.load(from:))
    }
}

nonisolated extension CookEntry {
    /// For the widget gallery.
    static var sample: CookEntry {
        let now = Date()
        let readings = (0...40).map { step in
            let elapsed = Double(step) / 40
            return ProbeReading(
                date: now.addingTimeInterval((elapsed - 1) * 60 * 60),
                meatCelsius: 5 + 50 * (1 - exp(-2 * elapsed)) / (1 - exp(-2)),
                ambientCelsius: 120,
                batteryPercent: 90
            )
        }
        let unit = TemperatureUnit.preferred(for: .current)
        return CookEntry(date: now, snapshot: CookSnapshot(
            startedAt: readings[0].date,
            targetCelsius: TemperatureUnit.fahrenheit.celsius(fromDegrees: 145),
            unit: unit,
            latest: readings.last,
            history: readings
        ))
    }
}

// MARK: Views

struct CookWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CookEntry

    var body: some View {
        if let snapshot = entry.snapshot, let reading = snapshot.latest, entry.phase == .current || entry.phase == .stale {
            let cook = CookDisplay(snapshot: snapshot, reading: reading, isStale: entry.phase == .stale)
            switch family {
            case .accessoryCircular: CircularView(cook: cook)
            case .accessoryRectangular: RectangularView(cook: cook)
            case .accessoryInline: InlineView(cook: cook)
            case .systemMedium: MediumView(cook: cook)
            default: SmallView(cook: cook)
            }
        } else {
            IdleView(isWaiting: entry.phase == .waiting)
        }
    }
}

/// A cook with a reading to show.
private struct CookDisplay {
    let snapshot: CookSnapshot
    let reading: ProbeReading
    let isStale: Bool

    var temperature: String { snapshot.unit.short(reading.meatCelsius) }
    var target: String { snapshot.unit.short(snapshot.targetCelsius) }

    var caption: String {
        if isStale { return "Old reading" }
        return snapshot.isTargetReached ? "Target reached" : "\(snapshot.degreesToGo ?? 0)° to go"
    }

    var tint: Color {
        if isStale { return .gray }
        return snapshot.isTargetReached ? Theme.hot : Theme.ember
    }

    var accessibilityLabel: Text {
        Text("Meat \(snapshot.unit.long(reading.meatCelsius)), target \(snapshot.unit.long(snapshot.targetCelsius)). \(caption). Updated \(reading.date, style: .time)")
    }
}

private struct SmallView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let cook: CookDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                // A tinted Home Screen would turn the face into a solid disc over the gauge.
                if renderingMode == .fullColor {
                    Circle()
                        .fill(Theme.dialFace)
                        .shadow(color: Theme.dialShadow, radius: 5, y: 3)
                }
                GaugeArc(
                    progress: max(0.001, cook.snapshot.progress),
                    lineWidth: 6,
                    needle: .full,
                    isMuted: cook.isStale,
                    isMonochrome: renderingMode != .fullColor
                )
                .widgetAccentable()
                .padding(renderingMode == .fullColor ? 5 : 0)
            }
            .frame(width: 54, height: 54)
            Spacer(minLength: 0)
            Text(cook.temperature)
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .opacity(cook.isStale ? 0.5 : 1)
            Text(cook.caption).font(.footnote.weight(.semibold))
            UpdatedText(date: cook.reading.date)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cook.accessibilityLabel)
    }
}

private struct MediumView: View {
    let cook: CookDisplay

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(cook.temperature)
                    .font(.system(size: 48, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(cook.tint)
                    .widgetAccentable()
                Text(cook.caption).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text("Target \(cook.target)")
                Text("Ambient \(cook.snapshot.unit.short(cook.reading.ambientCelsius))")
                UpdatedText(date: cook.reading.date)
            }
            .font(.caption)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: 118, alignment: .leading)
            CookChart(cook: cook)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cook.accessibilityLabel)
    }
}

/// Just the meat and its target. With the ambient temperature too, the meat's line would be flat.
private struct CookChart: View {
    let cook: CookDisplay

    var body: some View {
        let unit = cook.snapshot.unit
        Chart {
            ForEach(cook.snapshot.chart, id: \.date) { reading in
                LineMark(
                    x: .value("Time", reading.date),
                    y: .value("Temperature", unit.degrees(fromCelsius: reading.meatCelsius))
                )
            }
            .foregroundStyle(cook.isStale ? AnyShapeStyle(Color.gray) : AnyShapeStyle(Theme.needle))
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            RuleMark(y: .value("Target", unit.degrees(fromCelsius: cook.snapshot.targetCelsius)))
                .foregroundStyle(Theme.hot)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
        }
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .widgetAccentable()
    }
}

private struct CircularView: View {
    let cook: CookDisplay

    var body: some View {
        ZStack {
            GaugeArc(progress: max(0.001, cook.snapshot.progress), lineWidth: 5, needle: nil, isMonochrome: true)
                .widgetAccentable()
            Text(cook.temperature)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(.horizontal, 14)
            // An old reading must not pass for the current temperature.
            Image(systemName: cook.isStale ? "clock.badge.exclamationmark" : "flame.fill")
                .font(.system(size: 9, weight: .semibold))
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cook.accessibilityLabel)
    }
}

private struct RectangularView: View {
    let cook: CookDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(cook.temperature)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .widgetAccentable()
                Spacer()
                Text("Target \(cook.target)").font(.caption)
            }
            .monospacedDigit()
            Gauge(value: cook.snapshot.progress) { EmptyView() }
                .gaugeStyle(.accessoryLinearCapacity)
            HStack {
                Text(cook.caption)
                Spacer()
                Text(cook.reading.date, style: .time).foregroundStyle(.secondary)
            }
            .font(.caption2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cook.accessibilityLabel)
    }
}

private struct InlineView: View {
    let cook: CookDisplay

    var body: some View {
        Label("\(cook.temperature), \(cook.caption.lowercased(with: .current))", systemImage: "flame.fill")
            .accessibilityLabel(cook.accessibilityLabel)
    }
}

private struct UpdatedText: View {
    let date: Date

    var body: some View {
        Text("Updated \(date, style: .time)")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

/// No temperature to show: either no cook is running, or it's still looking for the thermometer.
private struct IdleView: View {
    @Environment(\.widgetFamily) private var family
    let isWaiting: Bool

    private var title: LocalizedStringKey { isWaiting ? "Waiting for a reading" : "No cook running" }
    private var symbol: String { isWaiting ? "dot.radiowaves.left.and.right" : "flame" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: symbol).font(.title2)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
        case .accessoryInline, .accessoryRectangular:
            Label(title, systemImage: symbol)
        default:
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .foregroundStyle(Theme.ember)
                    .widgetAccentable()
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
        }
    }
}

// MARK: Previews

#Preview("Small", as: .systemSmall) { CookWidget() } timeline: {
    CookEntry.sample
    CookEntry(date: .now.addingTimeInterval(CookSnapshot.staleAfter), snapshot: CookEntry.sample.snapshot)
    CookEntry(date: .now, snapshot: nil)
}

#Preview("Medium", as: .systemMedium) { CookWidget() } timeline: { CookEntry.sample }
#Preview("Circular", as: .accessoryCircular) { CookWidget() } timeline: { CookEntry.sample }
#Preview("Rectangular", as: .accessoryRectangular) { CookWidget() } timeline: { CookEntry.sample }
