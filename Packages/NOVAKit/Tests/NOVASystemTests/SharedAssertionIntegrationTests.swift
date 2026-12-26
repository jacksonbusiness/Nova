import XCTest
import NOVACore
@testable import NOVASystem

/// A real `SessionController` and a real `ScheduleManager`, sharing one `AssertionCoordinator` and one fake OS.
/// These tests show that manual and scheduled power never duplicate or release each other's assertions.
@MainActor
final class SharedAssertionIntegrationTests: XCTestCase {
    private var calendar: Calendar!
    private var clock: FakeScheduleClock!
    private var activity: FakeActivity!
    private var coordinator: AssertionCoordinator!
    private var sessionClock: FakeClock!
    private var sessionScheduler: FakeScheduler!
    private var power = PowerState(source: .ac, batteryPercent: 100)
    private var session: SessionController!
    private var manager: ScheduleManager!
    private var events: [SessionEvent] = []

    override func setUp() async throws {
        try await super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        clock = FakeScheduleClock(wall: calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 7))!)
        activity = FakeActivity()
        coordinator = AssertionCoordinator(activity: activity)
        sessionClock = FakeClock()
        sessionScheduler = FakeScheduler()
        session = SessionController(
            activity: ManualSessionActivity(coordinator: coordinator),
            clock: sessionClock,
            scheduler: sessionScheduler,
            readPowerState: { [unowned self] in self.power }
        )
        session.eventSink = { [unowned self] in self.events.append($0) }
        manager = ScheduleManager(
            snapshot: ScheduleSnapshot(schedules: [
                PowerSchedule(name: "Work", rule: try! ScheduleRule(days: .weekdays,
                                                                    start: TimeOfDay(hour: 8, minute: 0)!,
                                                                    end: TimeOfDay(hour: 23, minute: 0)!),
                              displayMode: .allowDisplaySleep),
            ]),
            coordinator: coordinator, clock: clock, scheduler: FakeScheduler(),
            calendar: { [unowned self] in self.calendar },
            persist: { _ in }, record: { _, _ in }
        )
    }

    private func setWall(_ hour: Int) {
        clock.set(wall: calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: hour))!)
    }

    func testManualSessionDuringAScheduleSharesOneAssertion() throws {
        setWall(10)
        manager.reconcile()
        XCTAssertEqual(activity.liveCount, 1)

        try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 600))
        XCTAssertEqual(activity.liveCount, 1, "a manual session on top of a schedule adds no second assertion")
        XCTAssertEqual(coordinator.activeSources.count, 2)
    }

    func testStoppingTheManualSessionKeepsTheScheduleRunning() throws {
        setWall(10)
        manager.reconcile()
        try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 600))
        session.stopSession()
        XCTAssertEqual(coordinator.activeSources.count, 1)
        XCTAssertEqual(activity.liveCount, 1, "the schedule's assertion survives the manual stop")
    }

    func testScheduleEndingKeepsTheManualSessionRunning() throws {
        setWall(22)
        manager.reconcile()
        try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 7_200))
        setWall(23)
        manager.reconcile()
        XCTAssertTrue(session.state.isActiveForTests)
        XCTAssertEqual(activity.liveCount, 1, "the manual session keeps the Mac awake when the schedule ends")
        XCTAssertTrue(session.holdsActivity)
    }

    func testQuitReleasesEveryAssertion() throws {
        setWall(10)
        manager.reconcile()
        try session.startSession(displayMode: .keepDisplayOn, duration: try .limited(seconds: 600))
        session.handleApplicationWillTerminate()
        XCTAssertEqual(coordinator.effectiveMode, .allowDisplaySleep, "the schedule still holds its own assertion")
        setWall(23)
        manager.reconcile()
        XCTAssertEqual(activity.liveCount, 0, "after both sources end, nothing remains")
    }

    func testControllerEventSinkRecordsStartAndEnd() throws {
        try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 600))
        session.stopSession()
        XCTAssertEqual(events.count, 2)
        if case .started = events[0] {} else { XCTFail("first event should be a start") }
        if case .ended(let completed) = events[1] {
            XCTAssertEqual(completed.endReason, .userStopped)
        } else {
            XCTFail("second event should be an end")
        }
    }

    func testControllerEventSinkRecordsExpiry() throws {
        try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 60))
        sessionClock.advance(seconds: 60)
        sessionScheduler.fireDue(at: sessionClock.reading.monotonic)
        guard case .ended(let completed) = events.last else { return XCTFail("expected an end event") }
        XCTAssertEqual(completed.endReason, .expired)
        XCTAssertEqual(activity.liveCount, 0)
    }

    func testRejectedStartEmitsNoEvent() throws {
        power = PowerState(source: .battery, batteryPercent: 5)
        XCTAssertThrowsError(try session.startSession(displayMode: .allowDisplaySleep, duration: try .limited(seconds: 60)))
        XCTAssertTrue(events.isEmpty)
    }
}

private extension SessionState {
    var isActiveForTests: Bool {
        if case .active = self { return true }
        return false
    }
}
