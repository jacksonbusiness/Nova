import XCTest
import Observation
import NOVACore
import NOVASystem
@testable import NOVA

/// Commands and state for the dashboard and menu bar, through the real composition root with fakes.
@MainActor
final class DashboardModelTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = TestHarness()
    }

    override func tearDown() async throws {
        harness.tearDown()
    }

    private var dashboard: DashboardModel { harness.environment.dashboard }
    private var controller: SessionController { harness.environment.sessionController }

    private func setMinutes(_ minutes: Int) {
        dashboard.setHours(minutes / 60)
        dashboard.setMinuteComponent(minutes % 60)
    }

    // MARK: - Starting and stopping from the dashboard

    func testStartFromDashboardWithDefaultsActivatesControllerAndSnapshot() {
        XCTAssertTrue(dashboard.start())
        XCTAssertTrue(controller.isConsistent)
        XCTAssertTrue(dashboard.snapshot().isActive)
        XCTAssertEqual(harness.activity.beginCount, 1)
        XCTAssertEqual(harness.activity.lastPreventDisplaySleep, false, "default mode allows display sleep")
        XCTAssertNil(dashboard.lastError)
    }

    func testStopFromDashboardEndsSessionAndRecordsUserStop() {
        dashboard.start()
        dashboard.stop()
        XCTAssertEqual(dashboard.snapshot().phase, .ended(.userStopped))
        XCTAssertEqual(harness.activity.endCount, 1)
        XCTAssertFalse(controller.holdsActivity)
    }

    func testRepeatedStopIsHarmless() {
        dashboard.start()
        dashboard.stop()
        dashboard.stop()
        XCTAssertEqual(harness.activity.endCount, 1)
    }

    // MARK: - Menu bar path shares the same model and controller

    func testMenuBarToggleStartsAndDashboardReflectsIt() {
        dashboard.toggle()
        XCTAssertTrue(dashboard.snapshot().isActive, "the dashboard sees the menu bar's start")
        XCTAssertTrue(controller.state.isActiveForTests)
    }

    func testMenuBarToggleStopsAndDashboardReflectsIt() {
        dashboard.start()
        dashboard.toggle()
        XCTAssertEqual(dashboard.snapshot().phase, .ended(.userStopped))
        XCTAssertEqual(harness.activity.endCount, 1)
    }

    func testDashboardAndMenuBarShareOneController() {
        // Both interfaces are built from one environment, so a start through either is one start.
        dashboard.start()
        XCTAssertThrowsError(try controller.startSession(displayMode: .keepDisplayOn,
                                                         duration: try .limited(seconds: 60))) {
            XCTAssertEqual($0 as? SessionControllerError, .sessionAlreadyActive)
        }
    }

    // MARK: - Validation before commands

    func testZeroMinutesIsRefusedBeforeReachingTheController() {
        setMinutes(0)
        XCTAssertFalse(dashboard.start())
        XCTAssertEqual(dashboard.lastError, Copy.setupError(.belowMinimum))
        XCTAssertEqual(harness.activity.beginCount, 0)
        XCTAssertEqual(controller.state, .inactive)
    }

    func testMoreThanTwentyFourHoursIsRefusedWithSetupMessage() {
        dashboard.setHours(24)
        dashboard.setMinuteComponent(5)
        XCTAssertEqual(dashboard.setup.minutes, 1_445)
        XCTAssertFalse(dashboard.start())
        XCTAssertEqual(dashboard.lastError, Copy.setupError(.exceedsMaximum))
        XCTAssertEqual(harness.activity.beginCount, 0)
    }

    func testExactlyTwentyFourHoursStarts() {
        dashboard.setHours(24)
        dashboard.setMinuteComponent(0)
        XCTAssertTrue(dashboard.start())
        XCTAssertEqual(controller.remainingTime(), .seconds(86_400))
    }

    func testStartBlockedReasonExplainsZeroDurationBeforeAnyAttempt() {
        setMinutes(0)
        XCTAssertEqual(dashboard.snapshot().startBlockedReason, Copy.setupError(.belowMinimum))
    }

    // MARK: - Controller errors surface as messages

    func testDuplicateStartShowsMessageAndKeepsSession() {
        dashboard.start()
        XCTAssertFalse(dashboard.start())
        XCTAssertEqual(dashboard.lastError, Copy.sessionError(.sessionAlreadyActive))
        XCTAssertTrue(dashboard.snapshot().isActive)
        XCTAssertEqual(harness.activity.beginCount, 1)
    }

    func testActivityFailureShowsMessageAndStartsNothing() {
        harness.activity.failNextBegin = true
        XCTAssertFalse(dashboard.start())
        XCTAssertEqual(dashboard.lastError, Copy.sessionError(.activityUnavailable(.unavailable)))
        XCTAssertEqual(dashboard.snapshot().phase, .ready)
        XCTAssertTrue(controller.isConsistent)
    }

    func testBatteryProtectionBlocksStartWithReasonAndNoActivity() {
        harness.power.state = PowerState(source: .battery, batteryPercent: 15)
        XCTAssertEqual(dashboard.snapshot().startBlockedReason,
                       Copy.sessionError(.batteryProtectionBlocksStart(batteryPercent: 15)))
        XCTAssertFalse(dashboard.start())
        XCTAssertEqual(harness.activity.beginCount, 0)
    }

    func testSuccessfulStartClearsAnEarlierMessage() {
        setMinutes(0)
        dashboard.start()
        XCTAssertNotNil(dashboard.lastError)
        setMinutes(30)
        XCTAssertTrue(dashboard.start())
        XCTAssertNil(dashboard.lastError)
    }

    func testDismissClearsMessage() {
        setMinutes(0)
        dashboard.start()
        dashboard.dismissError()
        XCTAssertNil(dashboard.lastError)
    }

    // MARK: - Power-change invalidation (no timer needed while idle)

    func testPowerChangeRevisionAdvancesSoIdleViewsRefresh() {
        let before = dashboard.powerRevision
        dashboard.notePowerChanged()
        XCTAssertEqual(dashboard.powerRevision, before + 1)
    }

    func testSnapshotReflectsPowerReadAtRenderTime() {
        harness.power.state = PowerState(source: .battery, batteryPercent: 42)
        XCTAssertEqual(dashboard.snapshot().power, PowerState(source: .battery, batteryPercent: 42))
    }

    // MARK: - Observation: the start explanation must update when the duration changes

    func testSnapshotIsObservedSoAZeroDurationUpdatesTheBlockedReason() {
        let flag = ChangeFlag()
        _ = withObservationTracking {
            dashboard.snapshot()
        } onChange: {
            MainActor.assumeIsolated { flag.changed = true }
        }
        setMinutes(0)
        XCTAssertTrue(flag.changed, "a change to the setup must invalidate anything that rendered the snapshot")
    }

    // MARK: - Remaining time

    func testSnapshotRemainingTimeCountsDownOnTheInjectedClock() {
        setMinutes(10)
        dashboard.start()
        harness.clock.advance(seconds: 120)
        XCTAssertEqual(dashboard.snapshot().remaining, .seconds(480))
    }

    // MARK: - Persistence and relaunch

    func testSetupEditsPersistAcrossRelaunch() {
        dashboard.setDisplayMode(.keepDisplayOn)
        setMinutes(90)
        let relaunched = harness.relaunched().dashboard
        XCTAssertEqual(relaunched.setup, SessionSetup(displayMode: .keepDisplayOn, minutes: 90))
    }

    func testActiveSessionIsNotRestoredAfterRelaunch() {
        dashboard.start()
        let relaunched = harness.relaunched()
        XCTAssertEqual(relaunched.sessionController.state, .inactive)
        XCTAssertFalse(relaunched.dashboard.snapshot().isActive)
    }
}

private extension SessionState {
    var isActiveForTests: Bool {
        if case .active = self { return true }
        return false
    }
}

@MainActor
private final class ChangeFlag {
    var changed = false
}
