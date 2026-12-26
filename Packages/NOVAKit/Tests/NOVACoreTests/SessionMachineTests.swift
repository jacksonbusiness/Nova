import XCTest
@testable import NOVACore

/// Deterministic tests for the session state machine. Every reading is passed explicitly.
/// No test sleeps or waits.
final class SessionMachineTests: XCTestCase {
    private let timeline = TestTimeline()

    private func at(_ seconds: Double) -> TimeReading { timeline.at(seconds) }

    private func machine(maximumSeconds: Double? = nil) throws -> SessionMachine {
        let maximum: SessionDuration = try maximumSeconds.map { try .limited(seconds: $0) } ?? .indefinite
        return SessionMachine(limits: SessionLimits(maximum: maximum))
    }

    private func started(seconds: Double? = 600, mode: DisplayMode = .keepDisplayOn) throws -> SessionMachine {
        var m = try machine()
        let duration: SessionDuration = try seconds.map { try .limited(seconds: $0) } ?? .indefinite
        try m.start(at: at(0), displayMode: mode, duration: duration)
        return m
    }

    private func completed(_ m: SessionMachine) -> CompletedSession? {
        if case .completed(let c) = m.state { return c }
        return nil
    }

    // MARK: - Normal start and stop

    func testStartFromInactiveBecomesActive() throws {
        var m = try machine()
        let outcome = try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 600))
        XCTAssertTrue(m.isActive)
        XCTAssertEqual(m.activeSession?.start, at(0))
        XCTAssertEqual(m.activeSession?.displayMode, .keepDisplayOn)
        XCTAssertEqual(outcome, .started(m.activeSession!))
    }

    func testStopActiveSessionCompletesAsUserStopped() throws {
        var m = try started()
        let outcome = try m.stop(at: at(30), because: .userStopped)
        let c = try XCTUnwrap(completed(m))
        XCTAssertEqual(c.endReason, .userStopped)
        XCTAssertEqual(c.endedAt, at(30))
        XCTAssertEqual(c.session.start, at(0))
        XCTAssertEqual(outcome, .ended(c))
        XCTAssertFalse(m.isActive)
    }

    func testStartAfterCompletedBeginsFreshSession() throws {
        var m = try started(mode: .keepDisplayOn)
        try m.stop(at: at(30), because: .userStopped)
        try m.start(at: at(100), displayMode: .allowDisplaySleep, duration: .indefinite)
        XCTAssertEqual(m.activeSession?.start, at(100))
        XCTAssertEqual(m.activeSession?.displayMode, .allowDisplaySleep)
        XCTAssertEqual(m.activeSession?.duration, .indefinite)
    }

    // MARK: - Duplicate starts

    func testSecondStartWhileActiveThrowsAndLeavesStateUnchanged() throws {
        var m = try started()
        let before = m
        XCTAssertThrowsError(try m.start(at: at(10), displayMode: .allowDisplaySleep, duration: .indefinite)) {
            XCTAssertEqual($0 as? SessionError, .alreadyActive)
        }
        XCTAssertEqual(m, before)
    }

    func testSecondStartWithSameParametersAlsoRejected() throws {
        var m = try started()
        XCTAssertThrowsError(try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 600)))
    }

    // MARK: - Repeated and inactive stops

    func testRepeatedStopIsIdempotentAndKeepsOriginalEnd() throws {
        var m = try started()
        try m.stop(at: at(30), because: .userStopped)
        let afterFirst = m
        XCTAssertEqual(try m.stop(at: at(99), because: .quit), .unchanged)
        XCTAssertEqual(m, afterFirst)
        XCTAssertEqual(completed(m)?.endedAt, at(30))
        XCTAssertEqual(completed(m)?.endReason, .userStopped)
    }

    func testStopWhileInactiveIsUnchanged() throws {
        var m = try machine()
        XCTAssertEqual(try m.stop(at: at(0), because: .userStopped), .unchanged)
        XCTAssertEqual(m.state, .inactive)
    }

    // MARK: - Every end reason

    func testEveryStopReasonMapsToItsEndReason() throws {
        let cases: [(StopReason, SessionEndReason)] = [
            (.userStopped, .userStopped),
            (.batteryProtection, .batteryProtection),
            (.quit, .quit),
        ]
        for (stop, expected) in cases {
            var m = try started()
            try m.stop(at: at(5), because: stop)
            XCTAssertEqual(completed(m)?.endReason, expected, "stop reason \(stop)")
        }
    }

    func testExpiryIsRecordedWhenScheduledEndIsEvaluated() throws {
        var m = try started(seconds: 600)
        let outcome = m.evaluateExpiry(at: at(600))
        XCTAssertEqual(completed(m)?.endReason, .expired)
        XCTAssertEqual(completed(m)?.endedAt, at(600))
        if case .ended = outcome {} else { XCTFail("expected .ended, got \(outcome)") }
    }

    func testEveryEndReasonIsRepresented() {
        XCTAssertEqual(Set(SessionEndReason.allCases), [.userStopped, .expired, .batteryProtection, .quit])
    }

    // MARK: - Maximum duration

    func testMaximumDurationIsEnforcedAtStart() throws {
        var m = try machine(maximumSeconds: 3600)
        XCTAssertThrowsError(try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 3601))) {
            XCTAssertEqual($0 as? SessionError, .durationExceedsLimit(maximumSeconds: 3600))
        }
        XCTAssertEqual(m.state, .inactive)
    }

    func testDurationExactlyAtMaximumIsAccepted() throws {
        var m = try machine(maximumSeconds: 3600)
        try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 3600))
        XCTAssertTrue(m.isActive)
    }

    func testIndefiniteRefusedWhenMaximumIsConfigured() throws {
        var m = try machine(maximumSeconds: 3600)
        XCTAssertThrowsError(try m.start(at: at(0), displayMode: .keepDisplayOn, duration: .indefinite)) {
            XCTAssertEqual($0 as? SessionError, .indefiniteNotAllowed)
        }
        XCTAssertEqual(m.state, .inactive)
    }

    func testIndefiniteAllowedWithoutMaximum() throws {
        var m = try machine()
        try m.start(at: at(0), displayMode: .keepDisplayOn, duration: .indefinite)
        XCTAssertTrue(m.isActive)
    }

    func testTwentyFourHourProductLimitAcceptsExactlyTwentyFourHours() throws {
        var m = SessionMachine(limits: ProductDefaults.sessionLimits)
        try m.start(at: at(0), displayMode: .keepDisplayOn, duration: .twentyFourHours)
        XCTAssertEqual(m.activeSession?.scheduledEnd, at(86_400).monotonic)
    }

    func testTwentyFourHourProductLimitRefusesOneSecondMore() throws {
        var m = SessionMachine(limits: ProductDefaults.sessionLimits)
        XCTAssertThrowsError(try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 86_401)))
    }

    func testMaximumDurationIsEnforcedByTheMachine() throws {
        var m = try machine(maximumSeconds: 3600)
        try m.start(at: at(0), displayMode: .keepDisplayOn, duration: try .limited(seconds: 3600))
        m.evaluateExpiry(at: at(3599.999))
        XCTAssertTrue(m.isActive)
        m.evaluateExpiry(at: at(3600))
        XCTAssertEqual(completed(m)?.endReason, .expired)
    }

    // MARK: - Invalid transitions

    func testStopWithReadingBeforeStartThrowsAndKeepsSession() throws {
        var m = try started()
        let before = m
        XCTAssertThrowsError(try m.stop(at: at(-1), because: .userStopped)) {
            XCTAssertEqual($0 as? SessionError, .timeBeforeStart)
        }
        XCTAssertEqual(m, before)
    }

    func testExpiryCheckBeforeStartDoesNothing() throws {
        var m = try started()
        XCTAssertEqual(m.evaluateExpiry(at: at(-1)), .unchanged)
        XCTAssertTrue(m.isActive)
    }

    func testExpiryCheckOnCompletedSessionDoesNothing() throws {
        var m = try started()
        m.evaluateExpiry(at: at(600))
        let before = m
        XCTAssertEqual(m.evaluateExpiry(at: at(700)), .unchanged)
        XCTAssertEqual(m, before)
    }

    func testExpiryCheckOnInactiveMachineDoesNothing() throws {
        var m = try machine()
        XCTAssertEqual(m.evaluateExpiry(at: at(0)), .unchanged)
        XCTAssertEqual(m.state, .inactive)
    }

    // MARK: - Boundaries

    func testStopAtExactStartIsAllowedWithZeroElapsed() throws {
        var m = try started()
        try m.stop(at: at(0), because: .userStopped)
        XCTAssertEqual(completed(m)?.endedAt, at(0))
        XCTAssertEqual(completed(m)?.session.elapsed(at: at(0).monotonic), .zero)
    }

    func testStopOneMillisecondBeforeEndIsUserStopped() throws {
        var m = try started(seconds: 600)
        try m.stop(at: at(599.999), because: .userStopped)
        XCTAssertEqual(completed(m)?.endReason, .userStopped)
    }

    func testStopExactlyAtScheduledEndIsExpired() throws {
        var m = try started(seconds: 600)
        try m.stop(at: at(600), because: .userStopped)
        XCTAssertEqual(completed(m)?.endReason, .expired)
        XCTAssertEqual(completed(m)?.endedAt, at(600))
    }

    func testOneSecondDurationExpiresOneSecondAfterStart() throws {
        var m = try started(seconds: 1)
        m.evaluateExpiry(at: at(0.999))
        XCTAssertTrue(m.isActive)
        m.evaluateExpiry(at: at(1))
        XCTAssertEqual(completed(m)?.endReason, .expired)
    }

    // MARK: - Time calculations

    func testRemainingTimeReflectsInjectedReading() throws {
        let m = try started(seconds: 600)
        let session = try XCTUnwrap(m.activeSession)
        XCTAssertEqual(session.remaining(at: at(0).monotonic), .seconds(600))
        XCTAssertEqual(session.remaining(at: at(240).monotonic), .seconds(360))
        XCTAssertEqual(session.remaining(at: at(900).monotonic), .zero)
    }

    // MARK: - Races and reentrancy

    func testSecondExpiryEvaluationReportsOnce() throws {
        var m = try started(seconds: 600)
        m.evaluateExpiry(at: at(600))
        let afterFirst = m
        XCTAssertEqual(m.evaluateExpiry(at: at(601)), .unchanged)
        XCTAssertEqual(m, afterFirst)
        XCTAssertEqual(completed(m)?.endedAt, at(600))
    }

    func testUserStopAfterExpiryDoesNotOverwriteExpiry() throws {
        var m = try started(seconds: 600)
        m.evaluateExpiry(at: at(600))
        let afterExpiry = m
        XCTAssertEqual(try m.stop(at: at(660), because: .userStopped), .unchanged)
        XCTAssertEqual(m, afterExpiry)
        XCTAssertEqual(completed(m)?.endReason, .expired)
    }

    func testExpiryAfterUserStopDoesNotOverwriteStop() throws {
        var m = try started(seconds: 600)
        try m.stop(at: at(100), because: .userStopped)
        let afterStop = m
        XCTAssertEqual(m.evaluateExpiry(at: at(600)), .unchanged)
        XCTAssertEqual(m, afterStop)
        XCTAssertEqual(completed(m)?.endReason, .userStopped)
        XCTAssertEqual(completed(m)?.endedAt, at(100))
    }

    func testLateExpiryAfterSleepRecordsScheduledEnd() throws {
        var m = try started(seconds: 600)
        m.evaluateExpiry(at: at(5_000))
        XCTAssertEqual(completed(m)?.endReason, .expired)
        XCTAssertEqual(completed(m)?.endedAt, at(600))
    }

    func testLateUserStopAfterSleepRecordsExpiryNotStop() throws {
        var m = try started(seconds: 600)
        let outcome = try m.stop(at: at(5_000), because: .userStopped)
        XCTAssertEqual(completed(m)?.endReason, .expired)
        XCTAssertEqual(completed(m)?.endedAt, at(600))
        if case .ended = outcome {} else { XCTFail("expected .ended") }
    }

    func testMachineIsAValueSoCopiesDoNotShareTransitions() throws {
        let original = try started()
        var copy = original
        try copy.stop(at: at(10), because: .userStopped)
        XCTAssertTrue(original.isActive)
        XCTAssertFalse(copy.isActive)
    }

    func testIdenticalEventSequencesProduceIdenticalStates() throws {
        func run() throws -> SessionMachine {
            var m = try machine(maximumSeconds: 3600)
            try m.start(at: at(0), displayMode: .allowDisplaySleep, duration: try .limited(seconds: 1200))
            _ = try? m.start(at: at(1), displayMode: .keepDisplayOn, duration: .indefinite)
            try m.stop(at: at(300), because: .userStopped)
            _ = try m.stop(at: at(301), because: .quit)
            m.evaluateExpiry(at: at(9_999))
            return m
        }
        XCTAssertEqual(try run(), try run())
    }
}
