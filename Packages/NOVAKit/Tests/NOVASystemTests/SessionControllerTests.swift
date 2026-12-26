import XCTest
import NOVACore
@testable import NOVASystem

/// Controller behavior with injected fakes. Nothing sleeps, nothing reads the real clock or power.
@MainActor
final class SessionControllerTests: XCTestCase {
    @MainActor
    private struct Harness {
        let activity = FakeActivity()
        let clock = FakeClock()
        let scheduler = FakeScheduler()
        let power: FakePower
        let controller: SessionController

        init(
            power: PowerState = PowerState(source: .ac, batteryPercent: 100),
            battery: BatteryProtection = ProductDefaults.batteryProtection,
            limits: SessionLimits = ProductDefaults.sessionLimits
        ) {
            let power = FakePower(power)
            self.power = power
            controller = SessionController(
                limits: limits,
                batteryProtection: battery,
                activity: activity,
                clock: clock,
                scheduler: scheduler,
                readPowerState: { power.state }
            )
        }

        /// Advances time and fires due wakeups, as the real scheduler would.
        func elapse(_ seconds: Double) {
            clock.advance(seconds: seconds)
            scheduler.fireDue(at: clock.reading.monotonic)
        }
    }

    private func keepDisplayOn(_ seconds: Double) throws -> SessionDuration {
        try .limited(seconds: seconds)
    }

    private func completedReason(_ controller: SessionController) -> SessionEndReason? {
        if case .completed(let c) = controller.state { return c.endReason }
        return nil
    }

    private func completedSession(_ controller: SessionController) -> CompletedSession? {
        if case .completed(let c) = controller.state { return c }
        return nil
    }

    // MARK: - Start

    func testSuccessfulStartBeginsOneActivityAndReportsActive() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.state.isActiveForTest)
        XCTAssertTrue(h.controller.holdsActivity)
        XCTAssertEqual(h.activity.begun.count, 1)
        XCTAssertTrue(h.activity.begun[0].preventDisplaySleep)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testAllowDisplaySleepRequestsSystemOnlyActivity() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .allowDisplaySleep, duration: keepDisplayOn(600))
        XCTAssertFalse(h.activity.begun[0].preventDisplaySleep)
    }

    func testDuplicateStartThrowsAndDoesNotBeginSecondActivity() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertThrowsError(try h.controller.startSession(displayMode: .allowDisplaySleep, duration: keepDisplayOn(60))) {
            XCTAssertEqual($0 as? SessionControllerError, .sessionAlreadyActive)
        }
        XCTAssertEqual(h.activity.begun.count, 1)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testStartRejectedByBatteryProtectionOnBatteryAtOrBelowThreshold() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 15))
        XCTAssertThrowsError(try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))) {
            XCTAssertEqual($0 as? SessionControllerError, .batteryProtectionBlocksStart(batteryPercent: 15))
        }
        XCTAssertEqual(h.activity.begun.count, 0)
        XCTAssertEqual(h.controller.state, .inactive)
    }

    func testStartAllowedOnBatteryAboveThreshold() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 21))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.holdsActivity)
    }

    func testStartAllowedOnACRegardlessOfChargeLevel() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 1))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.holdsActivity)
    }

    func testStartRejectedWhenDurationExceedsProductMaximum() throws {
        let h = Harness()
        XCTAssertThrowsError(try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(86_401))) {
            XCTAssertEqual($0 as? SessionControllerError,
                           .session(.durationExceedsLimit(maximumSeconds: 86_400)))
        }
        XCTAssertEqual(h.activity.begun.count, 0)
        XCTAssertEqual(h.controller.state, .inactive)
    }

    func testActivityFailureRollsBackAndAllowsRetry() throws {
        let h = Harness()
        h.activity.failNextBegin = true
        XCTAssertThrowsError(try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))) {
            XCTAssertEqual($0 as? SessionControllerError, .activityUnavailable(.unavailable))
        }
        XCTAssertEqual(h.controller.state, .inactive, "a failed activity must not report an active session")
        XCTAssertFalse(h.controller.holdsActivity)
        XCTAssertTrue(h.controller.isConsistent)
        XCTAssertTrue(h.scheduler.pending.isEmpty, "no wakeups may be armed for a session that never started")

        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.holdsActivity)
        XCTAssertEqual(h.activity.begun.count, 1, "only the successful begin is recorded")
    }

    // MARK: - Stop and exactly-once release

    func testStopEndsTheActivityExactlyOnce() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.elapse(30)
        let outcome = h.controller.stopSession()
        if case .ended(let c) = outcome {
            XCTAssertEqual(c.endReason, .userStopped)
        } else {
            XCTFail("expected .ended, got \(outcome)")
        }
        XCTAssertEqual(h.activity.endCount(for: token), 1)
        XCTAssertFalse(h.controller.holdsActivity)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testRepeatedStopIsHarmlessAndDoesNotEndActivityAgain() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.controller.stopSession()
        let afterFirst = h.controller.state
        XCTAssertEqual(h.controller.stopSession(), .unchanged)
        XCTAssertEqual(h.controller.stopSession(), .unchanged)
        XCTAssertEqual(h.controller.state, afterFirst)
        XCTAssertEqual(h.activity.endCount(for: token), 1)
    }

    func testStopWhileInactiveDoesNothing() {
        let h = Harness()
        XCTAssertEqual(h.controller.stopSession(), .unchanged)
        XCTAssertTrue(h.activity.endedTokenIDs.isEmpty)
    }

    func testStopCancelsAllPendingWakeups() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertFalse(h.scheduler.pending.isEmpty)
        h.controller.stopSession()
        XCTAssertTrue(h.scheduler.pending.isEmpty)
    }

    // MARK: - Expiry

    func testExpiryFromScheduledWakeupEndsSessionAndReleasesActivity() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.elapse(600)
        XCTAssertEqual(completedReason(h.controller), .expired)
        XCTAssertEqual(h.activity.endCount(for: token), 1)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testLateExpiryRecordsScheduledEndNotTheLateCheckTime() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let deadline = try XCTUnwrap(h.controller.state.activeDeadlineForTest)
        // The Mac slept through the deadline, and the timer fires much later.
        h.clock.advance(seconds: 5_000)
        h.scheduler.fireDue(at: h.clock.reading.monotonic)
        XCTAssertEqual(completedSession(h.controller)?.endedAt.monotonic, deadline)
        XCTAssertEqual(completedReason(h.controller), .expired)
    }

    func testExpiryAfterWakeIsDetectedEvenWhenTimerNeverFired() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.clock.advance(seconds: 700)                 // no scheduler firing at all
        h.controller.handleSystemDidWake()
        XCTAssertEqual(completedReason(h.controller), .expired)
        XCTAssertEqual(h.activity.endedTokenIDs.count, 1)
        XCTAssertTrue(h.scheduler.pending.isEmpty)
    }

    func testWakeBeforeExpiryKeepsTheSameActivity() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.clock.advance(seconds: 100)
        h.controller.handleSystemDidWake()
        XCTAssertTrue(h.controller.state.isActiveForTest)
        XCTAssertEqual(h.activity.begun.count, 1, "wake must not start a second activity")
        XCTAssertEqual(h.activity.endCount(for: token), 0)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testIndefiniteSessionNeverExpiresOnItsOwn() throws {
        let h = Harness(limits: SessionLimits(maximum: .indefinite))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: .indefinite)
        for _ in 0..<10 { h.elapse(100_000) }
        XCTAssertTrue(h.controller.state.isActiveForTest)
        XCTAssertTrue(h.controller.holdsActivity)
    }

    // MARK: - Battery protection

    func testBatteryThresholdReachedDuringSessionEndsIt() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 100))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        let token = h.activity.begun[0].token
        h.power.state = PowerState(source: .battery, batteryPercent: 20)
        h.controller.handlePowerSourceChanged()
        XCTAssertEqual(completedReason(h.controller), .batteryProtection)
        XCTAssertEqual(h.activity.endCount(for: token), 1)
    }

    func testBatteryAboveThresholdDuringSessionKeepsItRunning() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 100))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        h.power.state = PowerState(source: .battery, batteryPercent: 21)
        h.controller.handlePowerSourceChanged()
        XCTAssertTrue(h.controller.state.isActiveForTest)
    }

    func testChargerConnectedDuringSessionDoesNotEndIt() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 15 + 30))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        // The battery is low on power, but connecting the charger must not end the session.
        h.power.state = PowerState(source: .ac, batteryPercent: 10)
        h.controller.handlePowerSourceChanged()
        XCTAssertTrue(h.controller.state.isActiveForTest)
        XCTAssertTrue(h.controller.holdsActivity)
    }

    func testChargerDisconnectedAtHealthyChargeKeepsSessionRunning() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 60))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        h.power.state = PowerState(source: .battery, batteryPercent: 60)
        h.controller.handlePowerSourceChanged()
        XCTAssertTrue(h.controller.state.isActiveForTest)
    }

    func testHeartbeatCatchesBatteryDropWhenPowerNotificationIsMissed() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 100))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        h.power.state = PowerState(source: .battery, batteryPercent: 10)  // no notification sent
        h.elapse(SessionController.heartbeatInterval.timeIntervalForTest)
        XCTAssertEqual(completedReason(h.controller), .batteryProtection)
    }

    func testUpdatingBatteryRuleWhileActiveAppliesImmediately() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 10),
                        battery: BatteryProtection(isEnabled: false, thresholdPercent: 20))
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(3600))
        h.controller.updateBatteryProtection(BatteryProtection(isEnabled: true, thresholdPercent: 20))
        XCTAssertEqual(completedReason(h.controller), .batteryProtection)
    }

    // MARK: - Application termination

    func testApplicationTerminationEndsSessionWithQuitReason() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.controller.handleApplicationWillTerminate()
        XCTAssertEqual(completedReason(h.controller), .quit)
        XCTAssertEqual(h.activity.endCount(for: token), 1)
    }

    func testTerminationTwiceIsHarmless() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.controller.handleApplicationWillTerminate()
        h.controller.handleApplicationWillTerminate()
        XCTAssertEqual(h.activity.endedTokenIDs.count, 1)
    }

    // MARK: - Stale wakeups and races

    func testStaleWakeupFromEarlierSessionCannotAffectNewSession() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let firstToken = h.activity.begun[0].token
        let staleEntries = h.scheduler.pending
        h.controller.stopSession()

        h.elapse(100)
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let secondToken = h.activity.begun[1].token

        // Fire the first session's old wakeups anyway, as if cancellation had not stopped them.
        // Advance only to 650, so the second session (ending at 700 from its start at 100 plus 600)
        // is not due. Any effect would then be a bug.
        h.clock.advance(seconds: 550)
        let scheduledBefore = h.scheduler.entries.count
        for entry in staleEntries { entry.perform() }
        XCTAssertEqual(h.scheduler.entries.count, scheduledBefore,
                       "a stale wakeup must be ignored entirely, so it must not re-arm the new session")

        XCTAssertTrue(h.controller.state.isActiveForTest, "a stale wakeup must not end the new session")
        XCTAssertEqual(h.activity.endCount(for: firstToken), 1, "the old activity is ended exactly once")
        XCTAssertEqual(h.activity.endCount(for: secondToken), 0)
        XCTAssertTrue(h.controller.isConsistent)
    }

    func testReleaseHappensExactlyOnceAcrossCompetingEndPaths() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let token = h.activity.begun[0].token
        h.elapse(600)                                         // expiry wakeup wins
        h.controller.stopSession()                            // user stop arrives later
        h.controller.handleApplicationWillTerminate()         // quit arrives later
        h.controller.handleSystemDidWake()                    // wake arrives later
        XCTAssertEqual(h.activity.endCount(for: token), 1)
        XCTAssertEqual(completedReason(h.controller), .expired)
    }

    // MARK: - Wall-clock behavior

    func testForwardWallClockJumpDoesNotShortenSession() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.clock.jumpWallClock(bySeconds: 86_400)
        h.clock.advance(seconds: 300)
        h.controller.handleSystemDidWake()
        XCTAssertTrue(h.controller.state.isActiveForTest, "300 of 600 monotonic seconds have passed")
    }

    func testBackwardWallClockJumpDoesNotExtendSession() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.clock.jumpWallClock(bySeconds: -3_600)
        h.elapse(600)
        XCTAssertEqual(completedReason(h.controller), .expired, "a wall-clock rollback must not extend the session")
    }

    // MARK: - Preflight and remaining time (read-only queries used by the UI)

    func testStartRefusalIsNilWhenStartWouldSucceed() throws {
        let h = Harness()
        XCTAssertNil(h.controller.startRefusal(displayMode: .keepDisplayOn, duration: try keepDisplayOn(600)))
        XCTAssertEqual(h.activity.begun.count, 0, "a query must not begin an activity")
        XCTAssertEqual(h.controller.state, .inactive, "a query must not change state")
    }

    func testStartRefusalReportsDuplicateWithoutChangingState() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        let before = h.controller.state
        XCTAssertEqual(h.controller.startRefusal(displayMode: .keepDisplayOn, duration: try keepDisplayOn(60)),
                       .sessionAlreadyActive)
        XCTAssertEqual(h.controller.state, before)
        XCTAssertEqual(h.activity.begun.count, 1)
    }

    func testStartRefusalReportsBatteryBlockWithoutChangingState() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 15))
        XCTAssertEqual(h.controller.startRefusal(displayMode: .keepDisplayOn, duration: try .limited(seconds: 60)),
                       .batteryProtectionBlocksStart(batteryPercent: 15))
        XCTAssertEqual(h.controller.state, .inactive)
    }

    func testStartRefusalReportsDurationLimit() throws {
        let h = Harness()
        XCTAssertEqual(h.controller.startRefusal(displayMode: .keepDisplayOn, duration: try .limited(seconds: 86_401)),
                       .session(.durationExceedsLimit(maximumSeconds: 86_400)))
    }

    func testStartRefusalAgreesWithStartSession() throws {
        let h = Harness(power: PowerState(source: .battery, batteryPercent: 15))
        let refusal = h.controller.startRefusal(displayMode: .keepDisplayOn, duration: try keepDisplayOn(60))
        XCTAssertThrowsError(try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(60))) {
            XCTAssertEqual($0 as? SessionControllerError, refusal)
        }
    }

    func testRemainingTimeIsNilWhenInactiveAndCountsDownWhenActive() throws {
        let h = Harness()
        XCTAssertNil(h.controller.remainingTime())
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertEqual(h.controller.remainingTime(), .seconds(600))
        h.clock.advance(seconds: 150)
        XCTAssertEqual(h.controller.remainingTime(), .seconds(450))
        h.controller.stopSession()
        XCTAssertNil(h.controller.remainingTime())
    }

    // MARK: - Lifecycle invariants

    func testInvariantHoldsAcrossAMixedSequence() throws {
        let h = Harness(power: PowerState(source: .ac, batteryPercent: 100))
        XCTAssertTrue(h.controller.isConsistent)
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.isConsistent)
        h.elapse(100); h.controller.handleSystemDidWake()
        XCTAssertTrue(h.controller.isConsistent)
        h.controller.stopSession()
        XCTAssertTrue(h.controller.isConsistent)
        try h.controller.startSession(displayMode: .allowDisplaySleep, duration: keepDisplayOn(600))
        XCTAssertTrue(h.controller.isConsistent)
        h.elapse(600)
        XCTAssertTrue(h.controller.isConsistent)
        XCTAssertEqual(h.activity.begun.count, 2)
        XCTAssertEqual(h.activity.liveCount, 0, "no activity may remain after the sequence ends")
    }

    func testEverySessionEndsItsOwnActivityAndNoOther() throws {
        let h = Harness()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.controller.stopSession()
        try h.controller.startSession(displayMode: .keepDisplayOn, duration: keepDisplayOn(600))
        h.controller.handleApplicationWillTerminate()
        XCTAssertEqual(h.activity.begun.count, 2)
        XCTAssertEqual(h.activity.liveCount, 0)
        XCTAssertNotEqual(ObjectIdentifier(h.activity.begun[0].token as AnyObject),
                          ObjectIdentifier(h.activity.begun[1].token as AnyObject))
    }
}

private extension SessionState {
    var isActiveForTest: Bool {
        if case .active = self { return true }
        return false
    }

    var activeDeadlineForTest: ContinuousClock.Instant? {
        if case .active(let s) = self { return s.scheduledEnd }
        return nil
    }
}

private extension Duration {
    var timeIntervalForTest: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
