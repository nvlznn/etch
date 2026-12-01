import Foundation

/// Works out which habit reminders should be waiting to ring. Pure: plain values in, plain values
/// out, so it's tested without the notification center.
///
/// Reminders are scheduled one day at a time rather than as a repeating notification, so a day
/// that's already done or skipped can simply be left out. iOS keeps at most 64 pending
/// notifications per app, so the plan takes the soonest ones and is topped up whenever the app
/// or a widget touches the store.
nonisolated enum ReminderPlan {
    /// iOS's cap on pending local notifications for one app.
    static let systemLimit = 64
    /// How far ahead to look. Plenty for one or two habits; with many, `systemLimit` cuts in first.
    static let horizonDays = 30

    /// A habit as the plan needs it.
    struct Habit: Sendable {
        /// Stable across launches: `HabitID.encode` of the habit's persistent ID.
        var id: String
        var name: String
        /// Bits 0...6 are Sunday...Saturday, as in `Habit.weekdays`.
        var weekdays: Int
        /// Minutes after local midnight.
        var minute: Int
        /// Days already done or skipped: no reminder for those.
        var handled: Set<Day>
    }

    struct Reminder: Hashable, Sendable {
        var habitID: String
        var name: String
        /// The habit day the reminder is for; a check-in from it is recorded on this day.
        var day: Day
        /// The wall-clock date and time to ring. No time zone: it rings at this local time
        /// wherever the user is.
        var fire: DateComponents

        var identifier: String { Reminder.identifier(habitID: habitID, day: day) }

        static let prefix = "reminder|"

        static func identifier(habitID: String, day: Day) -> String {
            "\(prefix)\(day.yyyyMMdd)|\(habitID)"
        }

        /// The habit and day a reminder identifier was made from.
        static func parse(_ identifier: String) -> (habitID: String, day: Day)? {
            guard identifier.hasPrefix(prefix) else { return nil }
            let parts = identifier.dropFirst(prefix.count).split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let value = Int(parts[0]), let day = Day(yyyyMMdd: value) else { return nil }
            return (String(parts[1]), day)
        }
    }

    /// The reminders that should be pending at `now`, soonest first, at most `limit`.
    ///
    /// A reminder before `dayEndsAtHour` belongs to the previous habit day, the same way a
    /// check-in at that hour does.
    static func reminders(
        for habits: [Habit],
        now: Date,
        timeZone: TimeZone = .current,
        dayEndsAtHour: Int = 0,
        limit: Int = systemLimit,
        horizonDays: Int = horizonDays
    ) -> [Reminder] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let endHour = min(max(dayEndsAtHour, 0), 5)
        let firstDate = Day(now, timeZone: timeZone)

        var found: [(date: Date, reminder: Reminder)] = []
        for habit in habits {
            let minute = min(max(habit.minute, 0), 24 * 60 - 1)
            let hour = minute / 60
            for offset in 0..<horizonDays {
                let date = firstDate.adding(days: offset)
                let day = hour < endHour ? date.adding(days: -1) : date
                guard habit.weekdays & (1 << (day.weekday - 1)) != 0,
                      !habit.handled.contains(day)
                else { continue }

                let fire = DateComponents(
                    year: date.year, month: date.month, day: date.dayOfMonth,
                    hour: hour, minute: minute % 60
                )
                // A time skipped by a daylight-saving change rings at the next valid time.
                guard let at = calendar.nextDate(
                    after: calendar.startOfDay(for: date.date(timeZone: timeZone)).addingTimeInterval(-1),
                    matching: DateComponents(hour: hour, minute: minute % 60),
                    matchingPolicy: .nextTime
                ), at > now else { continue }

                found.append((at, Reminder(habitID: habit.id, name: habit.name, day: day, fire: fire)))
            }
        }
        return found
            .sorted { ($0.date, $0.reminder.identifier) < ($1.date, $1.reminder.identifier) }
            .prefix(limit)
            .map(\.reminder)
    }
}
