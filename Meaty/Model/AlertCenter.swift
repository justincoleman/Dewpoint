import AVFoundation
import UIKit
import UserNotifications

/// Notifications, plus an alarm sound that ignores the silent switch.
final class AlertCenter: NSObject {
    var onStopAlarm: (() -> Void)?
    private(set) var isPermissionDenied = false

    private var player: AVAudioPlayer?
    private var stopSoundTask: Task<Void, Never>?

    private nonisolated static let targetID = "target-reached"
    private nonisolated static let watchdogID = "no-readings"
    private nonisolated static let alarmCategory = "alarm"
    private nonisolated static let stopAction = "stop-alarm"

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let stop = UNNotificationAction(identifier: Self.stopAction, title: "Stop Alarm", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.alarmCategory, actions: [stop], intentIdentifiers: [], options: [])
        ])
    }

    func requestPermission() async {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        isPermissionDenied = granted != true
    }

    // MARK: Target reached

    func soundTargetAlarm(title: String, body: String) {
        let isPlaying = startSound()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = Self.alarmCategory
        // If the app couldn't play its own alarm, the notification plays the same sound.
        content.sound = isPlaying ? .default : UNNotificationSound(named: UNNotificationSoundName("Alarm.wav"))
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.targetID, content: content, trigger: nil)
        )
    }

    func stopTargetAlarm() {
        stopSoundTask?.cancel()
        stopSoundTask = nil
        stopSound()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.targetID])
    }

    private func startSound() -> Bool {
        guard let url = Bundle.main.url(forResource: "Alarm", withExtension: "wav") else { return false }
        do {
            // .playback ignores the silent switch. Ducking mixes with other audio, and iOS only
            // lets an app in the background start audio that mixes.
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            guard player.play() else { return false }
            self.player = player
        } catch {
            return false
        }
        stopSoundTask?.cancel()
        // The notification and the banner in the app stay up after the sound gives up.
        stopSoundTask = Task {
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { stopSound() }
        }
        return true
    }

    private func stopSound() {
        guard let player else { return }
        player.stop()
        self.player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Lost signal

    /// Schedules a warning for `delay` from now, replacing the one before. Each new reading
    /// pushes it back. iOS delivers it even if this app has been suspended or closed.
    func scheduleWatchdog(after delay: TimeInterval, body: String) {
        let content = UNMutableNotificationContent()
        content.title = "No reading for \(Int(delay / 60)) minutes"
        content.body = body
        content.interruptionLevel = .timeSensitive
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(
                identifier: Self.watchdogID,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            )
        )
    }

    func cancelWatchdog() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.watchdogID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.watchdogID])
    }
}

extension AlertCenter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // With the app open, the cook screen already shows the target alarm and plays its sound.
        let isTarget = notification.request.identifier == Self.targetID
        completionHandler(isTarget ? [] : [.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let shouldStop = response.actionIdentifier == Self.stopAction
        DispatchQueue.main.async {
            if shouldStop { self.onStopAlarm?() }
            completionHandler()
        }
    }
}
