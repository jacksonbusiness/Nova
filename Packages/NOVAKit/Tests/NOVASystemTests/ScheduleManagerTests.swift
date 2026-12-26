import XCTest
import NOVACore
@testable import NOVASystem

/// Schedule enforcement through the real coordinator, with a fake clock and a fake scheduler.
@MainActor
final class ScheduleManagerTests: XCTestCase {
    private var calendar: Calendar!
    private var clock: FakeScheduleClock!
    private var scheduler: FakeScheduler!
    private var activity: FakeActivity!
    private var coordinator: AssertionCoordinator!
    private var persisted: [ScheduleSnapshot] = []
    private var recorded: [(PowerActivityEntry.Kind, String)] = []

    override func setUp() async throws {
        try await super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        clock = FakeScheduleClock(wall: date(2026, 1, 5, 7, 0))   // Monday 07:00
        scheduler = FakeScheduler()
        activity = FakeActivity()
        coordinator = AssertionCoordinator(activity: activity)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func time(_ h: Int, _ m: Int = 0) -> TimeOfDay { TimeOfDay(hour: h, minute: m)! }

    private func makeManager(_ schedules: [PowerSchedule], master: Bool = true) -> ScheduleManager {
        ScheduleManager(
            snapshot: ScheduleSnapshot(schedules: schedules, isMasterEnabled: master),
            coordinator: coordinator, clock: clock, scheduler: scheduler,
            calendar: { [unowned self] in self.calendar },
            persist: { [weak self] in self?.persisted.append($0) },
            record: { [weak self] kind, message in self?.recorded.append((kind, message)) }
        )
    }

    private func weekday(_ name: String = "Work", _ days: Set<Weekday> = .weekdays, _ start: TimeOfDay = TimeOfDay(hour: 8, minute: 0)!,
                         _ end: TimeOfDay = TimeOfDay(hour: 23, minute: 0)!, mode: DisplayMode = .allowDisplaySleep, enabled: Bool = true) -> PowerSchedule {
        PowerSchedule(name: name, isEnabled: enabled, rule: try! ScheduleRule(days: days, start: start, end: end), displayMode: mode)
    }

    // MARK: - Activation at the right moments

    func testScheduleActivatesAtItsStartAndReleasesAtItsEnd() {
        let work = weekday()
        let manager = makeManager([work])
        manager.start()
        XCTAssertEqual(manager.activeScheduleIDs, [])
        XCTAssertEqual(manager.nextTransition?.date, date(2026, 1, 5, 8))

        clock.set(wall: date(2026, 1, 5, 8))
        scheduler.fireDue(at: clock.reading.monotonic)
        XCTAssertEqual(manager.activeScheduleIDs, [work.id])
        XCTAssertEqual(activity.liveCount, 1)
        XCTAssertEqual(manager.nextTransition?.date, date(2026, 1, 5, 23))

        clock.set(wall: date(2026, 1, 5, 23))
        scheduler.fireDue(at: clock.reading.monotonic)
        XCTAssertEqual(manager.activeScheduleIDs, [])
        XCTAssertEqual(activity.liveCount, 0, "the assertion is released at the end")
        XCTAssertEqual(activity.totalEnds, 1)
    }

    func testActivationAndReleaseAreRecordedOnce() {
        let work = weekday()
        let manager = makeManager([work])
        manager.start()
        clock.set(wall: date(2026, 1, 5, 9))
        manager.reconcile()
        manager.reconcile()                  // repeated reconciliation must not record twice
        XCTAssertEqual(recorded.filter { $0.0 == .scheduleActivated }.count, 1)
        clock.set(wall: date(2026, 1, 5, 23, 30))
        manager.reconcile()
        XCTAssertEqual(recorded.filter { $0.0 == .scheduleReleased }.count, 1)
    }

    // MARK: - Overlaps and the manual session

    func testOverlappingSchedulesShareOneAssertion() {
        let a = weekday("A", .everyDay, time(9), time(17))
        let b = weekday("B", .everyDay, time(12), time(20))
        let manager = makeManager([a, b])
        clock.set(wall: date(2026, 1, 5, 13))
        manager.reconcile()
        XCTAssertEqual(manager.activeScheduleIDs, [a.id, b.id])
        XCTAssertEqual(activity.liveCount, 1, "two schedules, one OS activity")
    }

    func testScheduleEndingDoesNotReleaseAManualSession() throws {
        let work = weekday(mode: .allowDisplaySleep)
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 22))
        manager.reconcile()
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        clock.set(wall: date(2026, 1, 5, 23, 1))
        manager.reconcile()
        XCTAssertEqual(coordinator.activeSources[.manualSession], .allowDisplaySleep,
                       "the manual session keeps its assertion when the schedule ends")
        XCTAssertEqual(activity.liveCount, 1)
    }

    func testDisplayModeOfTheScheduleIsRespected() {
        let presenting = weekday("Presenting", .everyDay, time(9), time(10), mode: .keepDisplayOn)
        let manager = makeManager([presenting])
        clock.set(wall: date(2026, 1, 5, 9, 30))
        manager.reconcile()
        XCTAssertEqual(activity.begun.last?.preventDisplaySleep, true)
    }

    // MARK: - Settings

    func testDisabledScheduleNeverActivates() {
        let off = weekday(enabled: false)
        let manager = makeManager([off])
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        XCTAssertEqual(manager.activeScheduleIDs, [])
        XCTAssertEqual(activity.beginCount, 0)
    }

    func testMasterSwitchOffReleasesEverything() {
        let work = weekday()
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        XCTAssertEqual(activity.liveCount, 1)
        manager.setMasterEnabled(false)
        XCTAssertEqual(activity.liveCount, 0)
        XCTAssertEqual(manager.activeScheduleIDs, [])
        XCTAssertEqual(persisted.last?.isMasterEnabled, false, "the switch is persisted")
    }

    func testEditingAScheduleReconcilesAndPersists() {
        let work = weekday()
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        manager.remove(id: work.id)
        XCTAssertEqual(activity.liveCount, 0)
        XCTAssertEqual(persisted.last?.schedules, [])
    }

    // MARK: - Wake, clock changes, and time zones

    func testWakeAfterAWindowEndedDuringSleepReleasesTheAssertion() {
        let work = weekday()
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        XCTAssertEqual(activity.liveCount, 1)
        // The Mac slept through the end of the window. No wake-up fired.
        clock.jumpWallClock(to: date(2026, 1, 5, 23, 30))
        manager.handleSystemDidWake()
        XCTAssertEqual(activity.liveCount, 0, "a window that ended during sleep is released on wake")
    }

    func testManualClockChangeIsReconciledImmediately() {
        let work = weekday()
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        clock.jumpWallClock(to: date(2026, 1, 5, 2))   // the user sets the clock back into the night
        manager.handleClockOrTimeZoneChange()
        XCTAssertEqual(activity.liveCount, 0)
    }

    func testTimeZoneChangeMovesTheWindowInLocalTime() {
        let morning = weekday("Morning", .everyDay, time(8), time(12))
        let manager = makeManager([morning])
        // 15:00 UTC on 2026-01-12: 10:00 in New York (inside), 15:00 in London (outside).
        clock.jumpWallClock(to: Date(timeIntervalSince1970: 1_768_230_000))
        manager.reconcile()
        XCTAssertEqual(manager.activeScheduleIDs, [morning.id])
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        manager.handleClockOrTimeZoneChange()
        XCTAssertEqual(manager.activeScheduleIDs, [], "the same instant is no longer in the window")
    }

    // MARK: - Failure

    func testAssertionFailureIsRecordedAndNothingIsHeld() {
        let work = weekday()
        let manager = makeManager([work])
        activity.failNextBegin = true
        clock.set(wall: date(2026, 1, 5, 10))
        manager.reconcile()
        XCTAssertEqual(manager.activeScheduleIDs, [])
        XCTAssertEqual(activity.liveCount, 0)
        XCTAssertTrue(recorded.contains { $0.0 == .assertionFailed })
    }

    // MARK: - Persistence and recovery

    func testSchedulesAreStoredWhenEdited() {
        let manager = makeManager([])
        manager.upsert(weekday())
        XCTAssertEqual(persisted.last?.schedules.count, 1)
    }

    func testRelaunchRecoversTheCurrentStateFromTheSchedulesAlone() {
        let work = weekday()
        let manager = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 12))
        manager.start()
        XCTAssertEqual(manager.activeScheduleIDs, [work.id], "a relaunch inside a window re-acquires it")
        XCTAssertEqual(activity.liveCount, 1)
    }

    func testNextTransitionIsTheSameAfterRelaunch() {
        let work = weekday()
        let first = makeManager([work])
        clock.set(wall: date(2026, 1, 5, 12))
        first.start()
        let second = makeManager([work])
        second.start()
        XCTAssertEqual(first.nextTransition, second.nextTransition)
    }
}
