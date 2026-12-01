import Foundation
import SwiftData
import UserNotifications

/// Turns a habit's `PersistentIdentifier` into a string an intent parameter or a notification can
/// hold, and back.
nonisolated enum HabitID {
    static func encode(_ id: PersistentIdentifier) -> String? {
        (try? JSONEncoder().encode(id)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func decode(_ string: String) -> PersistentIdentifier? {
        try? JSONDecoder().decode(PersistentIdentifier.self, from: Data(string.utf8))
    }
}

/// Habit reminders in the notification center. Shared by the app and the widgets: whichever one
/// changes the store calls `reschedule(in:)` so a check-in silences that day's reminder.
nonisolated enum Reminders {
    /// The notification category, which carries the Done button.
    static let category = "habitReminder"
    static let doneAction = "done"
    static let habitKey = "habitID"
    static let dayKey = "day"

    /// The category with its Done button. Registered by the app at launch.
    static var categories: Set<UNNotificationCategory> {
        let done = UNNotificationAction(
            identifier: doneAction,
            title: String(localized: "Done"),
            options: []
        )
        return [UNNotificationCategory(identifier: category, actions: [done], intentIdentifiers: [])]
    }

    /// Asks for permission if the user hasn't been asked yet, and says whether reminders can ring.
    @discardableResult
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        return await isAllowed()
    }

    static func isAllowed() async -> Bool {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    /// Replaces every pending reminder with what the store says now, and clears delivered
    /// reminders for days that are already done or skipped.
    static func reschedule(in context: ModelContext, now: Date = .now) async {
        let habits = (try? context.fetch(Habit.tracked)) ?? []
        let planned: [ReminderPlan.Habit] = habits.compactMap { habit in
            guard habit.reminderEnabled, let id = HabitID.encode(habit.persistentModelID) else { return nil }
            let done = (habit.checkIns ?? []).compactMap { Day(yyyyMMdd: $0.day) }
            return ReminderPlan.Habit(
                id: id, name: habit.name, weekdays: habit.weekdays,
                minute: habit.reminderMinute, handled: Set(done)
            )
        }
        let reminders = ReminderPlan.reminders(for: planned, now: now, dayEndsAtHour: Store.dayEndHour)
        let wanted = Set(reminders.map(\.identifier))

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(ReminderPlan.Reminder.prefix) }
        let stale = pending.filter { !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }

        // A delivered reminder sitting in Notification Center goes once its day is handled, its
        // reminder is turned off, or its habit is gone.
        let handled = Dictionary(uniqueKeysWithValues: planned.map { ($0.id, $0.handled) })
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        let cleared = delivered.filter { identifier in
            guard let (habitID, day) = ReminderPlan.Reminder.parse(identifier) else { return false }
            guard let days = handled[habitID] else { return true }
            return days.contains(day)
        }
        if !cleared.isEmpty { center.removeDeliveredNotifications(withIdentifiers: cleared) }

        guard await isAllowed() else { return }
        // Adding a request with an existing identifier replaces it, which picks up a new name
        // or time for a reminder that was already pending.
        for reminder in reminders {
            try? await center.add(request(for: reminder))
        }
    }

    private static func request(for reminder: ReminderPlan.Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.name
        content.body = String(localized: "Not done yet today.")
        content.sound = .default
        content.categoryIdentifier = category
        content.threadIdentifier = reminder.habitID
        content.userInfo = [habitKey: reminder.habitID, dayKey: reminder.day.yyyyMMdd]
        let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fire, repeats: false)
        return UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger)
    }
}
