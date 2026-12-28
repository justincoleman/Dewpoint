import ActivityKit
import ProbeKit
import SwiftUI
import WidgetKit

@main
struct MeatProbeWidgets: WidgetBundle {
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
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MeatTemperature(state: context.state, isStale: context.isStale)
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing) {
                        Text("Target \(context.state.unit.short(context.state.targetCelsius))")
                        Text("Ambient \(context.state.unit.short(context.state.ambientCelsius))")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    StatusLine(state: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Image(systemName: "flame.fill")
                    .foregroundStyle(context.state.tint)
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
            HStack(alignment: .firstTextBaseline) {
                MeatTemperature(state: state, isStale: isStale)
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

    var body: some View {
        Text(state.unit.short(state.meatCelsius))
            .monospacedDigit()
            .foregroundStyle(isStale ? Color.secondary : state.tint)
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

extension CookActivityAttributes.ContentState {
    fileprivate var tint: Color { isTargetReached ? .red : .orange }
}
