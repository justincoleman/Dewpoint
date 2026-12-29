import ActivityKit
import ProbeKit
import SwiftUI
import WidgetKit

@main
struct MeatyWidgets: WidgetBundle {
    var body: some Widget {
        CookWidget()
        CookLiveActivity()
    }
}

struct CookLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CookActivityAttributes.self) { context in
            LockScreenView(state: context.state, isStale: context.isStale)
                .padding()
                // The icon's night sky, whatever the iPhone's appearance.
                .environment(\.colorScheme, .dark)
                .activityBackgroundTint(Theme.night.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        MiniGauge(state: context.state, isStale: context.isStale, lineWidth: 5)
                            .frame(width: 38, height: 38)
                        MeatTemperature(state: context.state, isStale: context.isStale)
                            .font(.system(.title, design: .rounded, weight: .semibold))
                            // Without this, the narrow region wraps the degree sign onto its own line.
                            .fixedSize()
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing) {
                        Text("Target \(context.state.unit.short(context.state.targetCelsius))")
                        Text("Ambient \(context.state.unit.short(context.state.ambientCelsius))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    .fixedSize()
                    // Keeps the top line clear of the rounded corner.
                    .padding(.trailing, 8)
                    .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    StatusLine(state: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                MiniGauge(state: context.state, isStale: context.isStale, lineWidth: 3.5)
                    .frame(width: 22, height: 22)
            } compactTrailing: {
                MeatTemperature(state: context.state, isStale: context.isStale)
            } minimal: {
                MeatTemperature(state: context.state, isStale: context.isStale)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}

private struct LockScreenView: View {
    let state: CookActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                MiniGauge(state: state, isStale: isStale, lineWidth: 7)
                    .frame(width: 56, height: 56)
                MeatTemperature(state: state, isStale: isStale, restingStyle: .white)
                    .font(.system(size: 48, weight: .semibold, design: .rounded))
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Target \(state.unit.long(state.targetCelsius))")
                    Text("Ambient \(state.unit.long(state.ambientCelsius))")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .monospacedDigit()
            }
            StatusLine(state: state, isStale: isStale)
        }
    }
}

private struct MeatTemperature: View {
    let state: CookActivityAttributes.ContentState
    let isStale: Bool
    /// The color while the meat is still short of its target.
    var restingStyle = Theme.amber

    var body: some View {
        Text(state.unit.short(state.meatCelsius))
            .monospacedDigit()
            .foregroundStyle(isStale ? Color.secondary : state.isTargetReached ? Theme.ember : restingStyle)
    }
}

/// The app icon, showing how far along the cook is.
private struct MiniGauge: View {
    let state: CookActivityAttributes.ContentState
    let isStale: Bool
    let lineWidth: Double

    var body: some View {
        GaugeArc(
            progress: max(0.001, CookSnapshot.progress(meatCelsius: state.meatCelsius, targetCelsius: state.targetCelsius)),
            lineWidth: lineWidth,
            needle: .full,
            isMuted: isStale
        )
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }
}

/// Always says when the reading is from, because this view can outlive the signal.
private struct StatusLine: View {
    let state: CookActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Group {
            if isStale {
                Text("No reading since \(state.lastReading, style: .time)")
            } else if state.isTargetReached {
                Text("Target reached")
            } else {
                Text("Updated \(state.lastReading, style: .time)")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
