import Foundation
import ProbeKit
import WidgetKit

/// Hands the running cook to the widgets.
final class WidgetPublisher {
    /// iOS gives widgets a daily allowance of refreshes, and only those made with the app
    /// open are free. A long cook in the background has to make it last.
    private static let foregroundInterval: TimeInterval = 30
    private static let backgroundInterval: TimeInterval = 5 * 60

    private var publishedAt: Date?
    private var published: CookSnapshot?

    /// For changes that should show right away. Pass nil when no cook is running.
    func publish(_ snapshot: CookSnapshot?) {
        guard let url = CookSnapshot.sharedURL else { return }
        if let snapshot {
            guard snapshot != published else { return }
            try? snapshot.save(to: url)
        } else {
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            try? FileManager.default.removeItem(at: url)
        }
        published = snapshot
        publishedAt = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// For a new reading. Reaching the target always shows right away.
    func publishReading(isInBackground: Bool, _ snapshot: () -> CookSnapshot?) {
        let interval = isInBackground ? Self.backgroundInterval : Self.foregroundInterval
        let isDue = Date().timeIntervalSince(publishedAt ?? .distantPast) >= interval
        guard let snapshot = snapshot() else { return }
        let isNews = published?.latest == nil || snapshot.isTargetReached != published?.isTargetReached
        if isDue || isNews { publish(snapshot) }
    }
}
