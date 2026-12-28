import ActivityKit
import Foundation
import ProbeKit

/// The Live Activity. It does two jobs: it shows the temperature on the Lock Screen, and on
/// iOS 26 and later it lets the app keep scanning at full speed while the screen is lit.
final class CookActivity {
    typealias State = CookActivityAttributes.ContentState

    private var activity: Activity<CookActivityAttributes>?
    private var lastState: State?
    private var pendingChange: Task<Void, Never>?

    static var isEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// iOS only allows this while the app is open.
    func start(startedAt: Date, state: State) {
        let running = Activity<CookActivityAttributes>.activities.first {
            $0.activityState == .active || $0.activityState == .stale
        }
        if let running {
            activity = running
            update(state)
            return
        }
        activity = try? Activity.request(
            attributes: CookActivityAttributes(startedAt: startedAt),
            content: content(state)
        )
        lastState = state
    }

    func update(_ state: State) {
        guard let activity, needsUpdate(to: state) else { return }
        lastState = state
        let content = content(state)
        enqueue { await activity.update(content) }
    }

    func end() {
        activity = nil
        lastState = nil
        let running = Activity<CookActivityAttributes>.activities
        guard !running.isEmpty else { return }
        enqueue {
            for activity in running {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Runs changes one after another, so that a late update can't follow the end.
    private func enqueue(_ change: @escaping () async -> Void) {
        pendingChange = Task { [pendingChange] in
            await pendingChange?.value
            await change()
        }
    }

    /// Skips updates that would only change the time of the reading, unless it's getting old.
    private func needsUpdate(to state: State) -> Bool {
        guard var last = lastState else { return true }
        if state.lastReading.timeIntervalSince(last.lastReading) >= 30 { return true }
        last.lastReading = state.lastReading
        return last != state
    }

    private func content(_ state: State) -> ActivityContent<State> {
        ActivityContent(state: state, staleDate: state.lastReading.addingTimeInterval(120))
    }
}
