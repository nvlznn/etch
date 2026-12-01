import Foundation
import Testing
@testable import Etch

struct ReminderPlanTests {
    private let taipei = TimeZone(identifier: "Asia/Taipei")!

    private func habit(
        _ id: String = "read", weekdays: Int = 127, minute: Int = 9 * 60, handled: Set<Day> = []
    ) -> ReminderPlan.Habit {
        ReminderPlan.Habit(id: id, name: id, weekdays: weekdays, minute: minute, handled: handled)
    }

    private func plan(
        _ habits: [ReminderPlan.Habit], now: String, dayEndsAtHour: Int = 0, limit: Int = 64, horizon: Int = 7
    ) -> [ReminderPlan.Reminder] {
        ReminderPlan.reminders(
            for: habits, now: Date(now), timeZone: taipei,
            dayEndsAtHour: dayEndsAtHour, limit: limit, horizonDays: horizon
        )
    }

    /// 08:00 in Taipei on 2026-10-11 is before a 09:00 reminder, so today rings.
    @Test func ringsTodayWhenTheTimeIsStillAhead() {
        let reminders = plan([habit()], now: "2026-10-11T00:00:00Z")
        #expect(reminders.map(\.day) == (0..<7).map { Day(20261011).adding(days: $0) })
        #expect(reminders.first?.fire == DateComponents(year: 2026, month: 10, day: 11, hour: 9, minute: 0))
    }

    /// 10:00 in Taipei is past 09:00: the first reminder is tomorrow's.
    @Test func skipsTodayOnceTheTimeHasPassed() {
        let reminders = plan([habit()], now: "2026-10-11T02:00:00Z")
        #expect(reminders.first?.day == Day(20261012))
    }

    @Test func ringsOnlyOnScheduledWeekdays() {
        let monday = Day(20261012)
        let reminders = plan([habit(weekdays: 1 << (monday.weekday - 1))], now: "2026-10-11T00:00:00Z", horizon: 14)
        #expect(reminders.map(\.day) == [monday, monday.adding(days: 7)])
    }

    /// A day already done or skipped stays quiet; the next day still rings.
    @Test func handledDaysStayQuiet() {
        let reminders = plan([habit(handled: [Day(20261011)])], now: "2026-10-11T00:00:00Z", horizon: 2)
        #expect(reminders.map(\.day) == [Day(20261012)])
    }

    /// With the day ending at 03:00, a 01:00 reminder on the 12th is for the 11th.
    @Test func earlyMorningBelongsToThePreviousDay() {
        let reminders = plan(
            [habit(minute: 60, handled: [Day(20261011)])],
            now: "2026-10-11T00:00:00Z", dayEndsAtHour: 3, horizon: 4
        )
        #expect(reminders.map(\.day) == [Day(20261012), Day(20261013)])
        #expect(reminders.first?.fire == DateComponents(year: 2026, month: 10, day: 13, hour: 1, minute: 0))
    }

    /// The soonest reminders win when there are more than iOS will hold.
    @Test func keepsTheSoonestUpToTheLimit() {
        let reminders = plan(
            [habit("late", minute: 20 * 60), habit("early", minute: 7 * 60)],
            now: "2026-10-10T16:00:00Z", limit: 3
        )
        #expect(reminders.map(\.habitID) == ["early", "late", "early"])
        #expect(reminders.map(\.day) == [Day(20261011), Day(20261011), Day(20261012)])
    }

    @Test func identifierRoundTrips() {
        let id = #"{"implementation":{"primaryKey":"p1|x"}}"#
        let identifier = ReminderPlan.Reminder.identifier(habitID: id, day: Day(20261011))
        let parsed = ReminderPlan.Reminder.parse(identifier)
        #expect(parsed?.habitID == id)
        #expect(parsed?.day == Day(20261011))
        #expect(ReminderPlan.Reminder.parse("something-else") == nil)
    }
}
