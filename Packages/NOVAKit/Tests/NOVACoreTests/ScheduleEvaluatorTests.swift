import XCTest
@testable import NOVACore

/// Schedule evaluation with fixed calendars and dates. No test reads the real clock or waits.
final class ScheduleEvaluatorTests: XCTestCase {
    private func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        return calendar
    }

    private lazy var newYork = ScheduleEvaluator(calendar: calendar("America/New_York"))
    private lazy var london = ScheduleEvaluator(calendar: calendar("Europe/London"))

    /// A local wall-clock date in the given calendar's time zone.
    private func local(_ evaluator: ScheduleEvaluator, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        evaluator.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func time(_ hour: Int, _ minute: Int = 0) -> TimeOfDay { TimeOfDay(hour: hour, minute: minute)! }

    private func schedule(_ name: String, _ days: Set<Weekday>, _ start: TimeOfDay, _ end: TimeOfDay,
                          enabled: Bool = true) -> PowerSchedule {
        PowerSchedule(name: name, isEnabled: enabled, rule: try! ScheduleRule(days: days, start: start, end: end))
    }

    // Monday 2026-01-05 and the days after it are ordinary days in January (no DST change).

    // MARK: - Rule validation

    func testRuleRejectsNoDaysAndEmptyWindow() {
        XCTAssertThrowsError(try ScheduleRule(days: [], start: time(8), end: time(9))) {
            XCTAssertEqual($0 as? ScheduleError, .noDays)
        }
        XCTAssertThrowsError(try ScheduleRule(days: [.monday], start: time(8), end: time(8))) {
            XCTAssertEqual($0 as? ScheduleError, .emptyWindow)
        }
    }

    func testTimeOfDayRejectsOutOfRangeValues() {
        XCTAssertNil(TimeOfDay(hour: 24, minute: 0))
        XCTAssertNil(TimeOfDay(hour: 12, minute: 60))
        XCTAssertEqual(TimeOfDay(hour: 23, minute: 59)?.minutesFromMidnight, 1_439)
    }

    // MARK: - Activity at a moment

    func testWeekdayScheduleActiveOnAWeekdayAndNotOnTheWeekend() {
        let work = schedule("Work", .weekdays, time(8), time(23))
        let monday = local(newYork, 2026, 1, 5, 10)
        let saturday = local(newYork, 2026, 1, 10, 10)
        XCTAssertEqual(newYork.activeScheduleIDs(at: monday, among: [work]), [work.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: saturday, among: [work]), [])
    }

    func testWindowIncludesItsStartAndExcludesItsEnd() {
        let work = schedule("Work", .weekdays, time(8), time(23))
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 5, 8, 0), among: [work]), [work.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 5, 7, 59), among: [work]), [])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 5, 22, 59), among: [work]), [work.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 5, 23, 0), among: [work]), [])
    }

    func testDisabledScheduleIsNeverActive() {
        let off = schedule("Off", .everyDay, time(0, 0 + 1), time(23), enabled: false)
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 5, 12), among: [off]), [])
    }

    // MARK: - Overnight

    func testOvernightWindowContinuesIntoTheFollowingMorning() {
        // Saturday 22:00 to 01:00 means Saturday 22:00 until Sunday 01:00.
        let late = schedule("Late", [.saturday], time(22), time(1))
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 10, 23), among: [late]), [late.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 11, 0, 30), among: [late]), [late.id],
                       "Sunday 00:30 belongs to Saturday's window")
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 11, 1, 0), among: [late]), [])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 9, 23), among: [late]), [],
                       "Friday night is not a Saturday window")
    }

    func testSpecExampleWeekdaysWeekendsAndSundayTogether() {
        let weekdays = schedule("Weekdays", .weekdays, time(8), time(23))
        let saturday = schedule("Saturday", [.saturday], time(10), time(1))
        let sunday = schedule("Sunday", [.sunday], time(9), time(22))
        let all = [weekdays, saturday, sunday]
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 9, 21), among: all), [weekdays.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 10, 12), among: all), [saturday.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 11, 0, 30), among: all), [saturday.id])
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 11, 12), among: all), [sunday.id])
    }

    func testOverlappingSchedulesBothReportActive() {
        let a = schedule("A", .everyDay, time(9), time(17))
        let b = schedule("B", .everyDay, time(12), time(20))
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 1, 7, 14), among: [a, b]), [a.id, b.id])
    }

    // MARK: - Time zones

    func testSameInstantIsInDifferentWindowsInDifferentTimeZones() {
        // 15:00 UTC on 2026-01-12 is 10:00 in New York and 15:00 in London.
        let instant = Date(timeIntervalSince1970: 1_768_230_000)
        let morning = schedule("Morning", .everyDay, time(8), time(12))
        XCTAssertEqual(newYork.activeScheduleIDs(at: instant, among: [morning]), [morning.id])
        XCTAssertEqual(london.activeScheduleIDs(at: instant, among: [morning]), [])
    }

    // MARK: - Daylight saving time

    func testSpringForwardWindowThatStraddlesTheGapIsOneAndAHalfRealHours() {
        // US DST starts Sunday 8 March 2026: clocks go from 02:00 to 03:00.
        // 01:30 to 04:00 spans the gap: 01:30 EST to 04:00 EDT is 1.5 real hours, not 2.5.
        let window = schedule("Gap", .everyDay, time(1, 30), time(4))
        let day = newYork.window(starting: local(newYork, 2026, 3, 8, 12), for: window.rule)
        XCTAssertEqual(day?.duration, 1.5 * 3600)
        XCTAssertEqual(newYork.activeScheduleIDs(at: local(newYork, 2026, 3, 8, 3, 30), among: [window]), [window.id])
    }

    func testFallBackWindowThatStraddlesTheRepeatIsThreeAndAHalfRealHours() {
        // US DST ends Sunday 1 November 2026: clocks go from 02:00 back to 01:00.
        // 00:30 to 03:00 wall-clock contains 2.5 wall hours but 3.5 real hours.
        let window = schedule("Repeat", .everyDay, time(0, 30), time(3))
        let day = newYork.window(starting: local(newYork, 2026, 11, 1, 12), for: window.rule)
        XCTAssertEqual(day?.duration, 3.5 * 3600)
    }

    func testOrdinaryDayWindowIsItsWallClockLength() {
        let daily = schedule("Daily", .everyDay, time(8), time(20))
        XCTAssertEqual(newYork.window(starting: local(newYork, 2026, 3, 9, 12), for: daily.rule)?.duration, 12 * 3600)
    }

    func testNonexistentStartTimeOnSpringForwardResolvesForward() {
        // 02:30 does not exist on 8 March 2026 in New York. A 02:30 start resolves to 03:00.
        let early = schedule("Early", .everyDay, time(2, 30), time(6))
        let window = newYork.window(starting: local(newYork, 2026, 3, 8, 12), for: early.rule)
        let expected = local(newYork, 2026, 3, 8, 3, 0)
        XCTAssertEqual(window?.start, expected)
    }

    // MARK: - Next transition

    func testNextTransitionIsTheEndOfTheCurrentWindow() {
        let work = schedule("Work", .weekdays, time(8), time(23))
        let next = newYork.nextTransition(after: local(newYork, 2026, 1, 5, 9), among: [work])
        XCTAssertEqual(next?.date, local(newYork, 2026, 1, 5, 23))
        XCTAssertEqual(next?.isActivating, false)
    }

    func testNextTransitionSkipsTheWeekendAfterFriday() {
        let work = schedule("Work", .weekdays, time(8), time(23))
        let next = newYork.nextTransition(after: local(newYork, 2026, 1, 9, 23, 30), among: [work])
        XCTAssertEqual(next?.date, local(newYork, 2026, 1, 12, 8), "the next start is Monday 08:00")
        XCTAssertEqual(next?.isActivating, true)
    }

    func testNextTransitionIgnoresDisabledSchedules() {
        let off = schedule("Off", .everyDay, time(8), time(9), enabled: false)
        XCTAssertNil(newYork.nextTransition(after: local(newYork, 2026, 1, 5, 7), among: [off]))
    }

    func testNextTransitionAtExactBoundaryIsTheFollowingOne() {
        let work = schedule("Work", .weekdays, time(8), time(23))
        let next = newYork.nextTransition(after: local(newYork, 2026, 1, 5, 8, 0), among: [work])
        XCTAssertEqual(next?.date, local(newYork, 2026, 1, 5, 23), "the start that is 'now' is not a future transition")
    }

    func testRestartRecoveryNeedsNoHistory() {
        // The evaluator is a pure function of the instant, so asking after a restart gives the same answer.
        let work = schedule("Work", .weekdays, time(8), time(23))
        let instant = local(newYork, 2026, 1, 6, 15)
        XCTAssertEqual(newYork.activeScheduleIDs(at: instant, among: [work]),
                       ScheduleEvaluator(calendar: calendar("America/New_York")).activeScheduleIDs(at: instant, among: [work]))
    }
}
