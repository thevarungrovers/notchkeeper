import Foundation
import Testing
@testable import Notchkeeper

@Suite struct DoNotDisturbTests {
    typealias R = DNDRules

    /// A fixed calendar, so the tests don't depend on this Mac's time zone.
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// 2026-11-23 is a Monday (weekday 2).
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    let lunch = QuietHours(days: QuietHours.weekdays, start: 12 * 60, end: 13 * 60)
    let nights = QuietHours(days: QuietHours.weekdays, start: 22 * 60, end: 8 * 60)

    // MARK: Quiet hours

    @Test func aDaytimeRangeCoversOnlyItsDaysAndTimes() {
        #expect(lunch.end(ofBlockContaining: at(23, 12, 30), calendar: calendar) == at(23, 13))
        #expect(lunch.end(ofBlockContaining: at(23, 13), calendar: calendar) == nil)
        #expect(lunch.end(ofBlockContaining: at(23, 11, 59), calendar: calendar) == nil)
        // Saturday the 28th isn't a weekday.
        #expect(lunch.end(ofBlockContaining: at(28, 12, 30), calendar: calendar) == nil)
    }

    @Test func anOvernightRangeRunsIntoTheNextDay() {
        // Monday 23:00 → ends Tuesday 08:00.
        #expect(nights.end(ofBlockContaining: at(23, 23), calendar: calendar) == at(24, 8))
        // Tuesday 07:00 is still Monday night's block.
        #expect(nights.end(ofBlockContaining: at(24, 7), calendar: calendar) == at(24, 8))
        #expect(nights.end(ofBlockContaining: at(24, 8), calendar: calendar) == nil)
        // Saturday morning belongs to Friday night, which is a weekday.
        #expect(nights.end(ofBlockContaining: at(28, 7), calendar: calendar) == at(28, 8))
        // Sunday morning belongs to Saturday night, which isn't.
        #expect(nights.end(ofBlockContaining: at(29, 7), calendar: calendar) == nil)
        // Monday morning belongs to Sunday night: also not a weekday.
        #expect(nights.end(ofBlockContaining: at(23, 7), calendar: calendar) == nil)
    }

    @Test func aRangeWithNoDaysNeverApplies() {
        let none = QuietHours(days: [], start: 0, end: 23 * 60)
        #expect(none.end(ofBlockContaining: at(23, 12), calendar: calendar) == nil)
    }

    @Test func overlappingRangesEndAtTheLatest() {
        let long = QuietHours(days: QuietHours.everyDay, start: 11 * 60, end: 15 * 60)
        #expect(R.scheduledEnd(at: at(23, 12, 30), schedule: [lunch, long], calendar: calendar) == at(23, 15))
    }

    // MARK: On or off

    @Test func aTimerTurnsItOnUntilItRunsOut() {
        let timer = at(23, 15)
        #expect(R.isOn(at: at(23, 14), timer: timer, skipUntil: nil, schedule: [], calendar: calendar))
        #expect(!R.isOn(at: at(23, 15), timer: timer, skipUntil: nil, schedule: [], calendar: calendar))
        #expect(R.endsAt(at(23, 14), timer: timer, skipUntil: nil, schedule: [], calendar: calendar) == timer)
    }

    @Test func untilTurnedOffHasNoEnd() {
        #expect(R.isOn(at: at(23, 14), timer: R.indefinitely, skipUntil: nil, schedule: [nights], calendar: calendar))
        #expect(R.endsAt(at(23, 23), timer: R.indefinitely, skipUntil: nil, schedule: [nights], calendar: calendar) == nil)
    }

    @Test func quietHoursTurnItOn() {
        #expect(R.isOn(at: at(23, 12, 10), timer: nil, skipUntil: nil, schedule: [lunch], calendar: calendar))
        #expect(!R.isOn(at: at(23, 14), timer: nil, skipUntil: nil, schedule: [lunch], calendar: calendar))
        #expect(R.endsAt(at(23, 12, 10), timer: nil, skipUntil: nil, schedule: [lunch], calendar: calendar) == at(23, 13))
    }

    @Test func eitherTheTimerOrQuietHoursIsEnough() {
        // A timer to 12:30 inside lunch: on until lunch ends at 13:00.
        let now = at(23, 12, 10)
        #expect(R.endsAt(now, timer: at(23, 12, 30), skipUntil: nil, schedule: [lunch], calendar: calendar) == at(23, 13))
        // A timer past lunch: on until the timer runs out.
        #expect(R.endsAt(now, timer: at(23, 14), skipUntil: nil, schedule: [lunch], calendar: calendar) == at(23, 14))
    }

    @Test func turningItOffSkipsTheRestOfTheBlockOnly() {
        let skip = at(23, 13)
        #expect(!R.isOn(at: at(23, 12, 30), timer: nil, skipUntil: skip, schedule: [lunch], calendar: calendar))
        // The next day's lunch comes back.
        #expect(R.isOn(at: at(24, 12, 30), timer: nil, skipUntil: skip, schedule: [lunch], calendar: calendar))
        // A timer started afterwards still works.
        #expect(R.isOn(at: at(23, 12, 30), timer: at(23, 12, 45), skipUntil: skip, schedule: [lunch], calendar: calendar))
    }

    @Test func nextMorningIsTheNextNineOClock() {
        #expect(R.nextMorning(after: at(23, 22), calendar: calendar) == at(24, 9))
        #expect(R.nextMorning(after: at(23, 2), calendar: calendar) == at(23, 9))
    }

    @Test func describesTimesRelativeToToday() {
        let now = at(23, 10)
        let today = DoNotDisturb.describe(at(23, 15), now: now, calendar: calendar)
        let tomorrow = DoNotDisturb.describe(at(24, 9), now: now, calendar: calendar)
        #expect(!today.contains("tomorrow"))
        #expect(tomorrow.hasPrefix("tomorrow, "))
    }
}
