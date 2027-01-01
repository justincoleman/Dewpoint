import Foundation
import Observation
import ProbeKit
import UserNotifications

/// Keeps each room's notifications in step with its latest reading.
@MainActor @Observable
final class Reminders {
  private(set) var denied = false
  /// The next quiet reminder iOS holds for each room, read back after scheduling.
  private(set) var next = [UUID: Date]()
  @ObservationIgnored private var updated = [UUID: Date]()

  func allow() async -> Bool {
    let granted =
      (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])) ?? false
    denied = !granted
    return granted
  }

  /// Called for every live reading, but reschedules at most once a minute unless forced.
  func update(_ room: Room, force: Bool = false) {
    if !force {
      guard room.remindAfterDays != nil else { return }
      if let last = updated[room.id], Date().timeIntervalSince(last) < 60 { return }
    }
    updated[room.id] = .now
    Task { await schedule(room) }
  }

  private func schedule(_ room: Room) async {
    let center = UNUserNotificationCenter.current()
    let wanted = room.reminders
    let ids = Set(wanted.map(\.id))
    center.removePendingNotificationRequests(
      withIdentifiers: room.reminderIDs.filter { !ids.contains($0) })
    for reminder in wanted {
      let content = UNMutableNotificationContent()
      content.title = reminder.title
      content.body = reminder.body
      content.sound = .default
      let trigger: UNCalendarNotificationTrigger
      switch reminder.timing {
      case .daily(let hour):
        trigger = UNCalendarNotificationTrigger(
          dateMatching: DateComponents(hour: hour), repeats: true)
      case .once(let date):
        guard date > .now else { continue }
        trigger = UNCalendarNotificationTrigger(
          dateMatching: Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date), repeats: false)
      }
      // The same identifier replaces the earlier reminder.
      try? await center.add(
        UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }
    await refresh(room)
  }

  func cancel(_ room: Room) {
    UNUserNotificationCenter.current().removePendingNotificationRequests(
      withIdentifiers: room.reminderIDs)
    next[room.id] = nil
    updated[room.id] = nil
  }

  func refresh(_ room: Room) async {
    let center = UNUserNotificationCenter.current()
    denied = await center.notificationSettings().authorizationStatus == .denied
    let pending = await center.pendingNotificationRequests()
    next[room.id] =
      pending.filter { $0.identifier == room.reminderIDs[1] }
      .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.first
  }
}
