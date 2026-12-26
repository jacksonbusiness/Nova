import XCTest
import NOVACore
@testable import NOVASystem

/// The coordinator is the only owner of OS activities. These tests count begins and ends to prove there
/// is never more than one live activity, and that releases never remove another source's requirement.
@MainActor
final class AssertionCoordinatorTests: XCTestCase {
    private var activity: FakeActivity!
    private var coordinator: AssertionCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        activity = FakeActivity()
        coordinator = AssertionCoordinator(activity: activity)
    }

    private func schedule(_ n: Int) -> AssertionCoordinator.Source { .schedule(UUID(uuidString: "00000000-0000-4000-8000-00000000000\(n)")!) }

    func testOneSourceBeginsOneActivity() throws {
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(activity.liveCount, 1)
        XCTAssertEqual(coordinator.effectiveMode, .allowDisplaySleep)
        XCTAssertTrue(coordinator.isConsistent)
    }

    func testSecondSourceWithSameModeAddsNoActivity() throws {
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        XCTAssertEqual(activity.beginCount, 1, "no duplicate assertion for the same requirement")
        XCTAssertEqual(activity.liveCount, 1)
    }

    func testUnionKeepsTheDisplayOnWhileAnySourceNeedsIt() throws {
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        try coordinator.acquire(.manualSession, mode: .keepDisplayOn)
        XCTAssertEqual(coordinator.effectiveMode, .keepDisplayOn)
        XCTAssertEqual(activity.liveCount, 1, "upgrading ends the old activity and keeps exactly one")
        XCTAssertEqual(activity.begun.last?.preventDisplaySleep, true)
    }

    func testReleasingTheDisplaySourceDowngradesWithoutDroppingTheSystemRequirement() throws {
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        try coordinator.acquire(.manualSession, mode: .keepDisplayOn)
        coordinator.release(.manualSession)
        XCTAssertEqual(coordinator.effectiveMode, .allowDisplaySleep)
        XCTAssertEqual(activity.liveCount, 1)
        XCTAssertEqual(activity.begun.last?.preventDisplaySleep, false)
    }

    func testReleasingOneSourceNeverReleasesAnother() throws {
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        coordinator.release(.manualSession)
        XCTAssertEqual(coordinator.effectiveMode, .allowDisplaySleep, "the schedule still needs the Mac awake")
        XCTAssertEqual(activity.liveCount, 1)
    }

    func testReleasingEverySourceEndsTheActivityExactlyOnce() throws {
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        coordinator.release(.manualSession)
        coordinator.release(schedule(1))
        XCTAssertNil(coordinator.effectiveMode)
        XCTAssertEqual(activity.liveCount, 0)
        XCTAssertEqual(activity.totalEnds, 1, "one activity was begun, so one end")
        XCTAssertTrue(coordinator.isConsistent)
    }

    func testRepeatedReleaseIsHarmless() throws {
        try coordinator.acquire(.manualSession, mode: .allowDisplaySleep)
        coordinator.release(.manualSession)
        coordinator.release(.manualSession)
        XCTAssertEqual(activity.totalEnds, 1)
    }

    func testReacquiringTheSameSourceUpdatesItsMode() throws {
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        try coordinator.acquire(schedule(1), mode: .keepDisplayOn)
        XCTAssertEqual(coordinator.activeSources[schedule(1)], .keepDisplayOn)
        XCTAssertEqual(activity.liveCount, 1)
    }

    // MARK: - Failure handling

    func testFailedAcquireRollsTheSourceBackAndLeavesNothingHeld() {
        activity.failNextBegin = true
        XCTAssertThrowsError(try coordinator.acquire(.manualSession, mode: .keepDisplayOn))
        XCTAssertNil(coordinator.effectiveMode)
        XCTAssertTrue(coordinator.activeSources.isEmpty)
        XCTAssertEqual(activity.liveCount, 0)
        XCTAssertTrue(coordinator.isConsistent)
    }

    func testFailedUpgradeKeepsTheExistingWeakerActivityAndTheSourcesBefore() throws {
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        activity.failNextBegin = true
        XCTAssertThrowsError(try coordinator.acquire(.manualSession, mode: .keepDisplayOn))
        XCTAssertEqual(coordinator.effectiveMode, .allowDisplaySleep, "the earlier requirement still holds")
        XCTAssertEqual(activity.liveCount, 1)
        XCTAssertNil(coordinator.activeSources[.manualSession])
    }

    func testFailedDowngradeKeepsTheStrongerActivityAndRetriesLater() throws {
        try coordinator.acquire(schedule(1), mode: .allowDisplaySleep)
        try coordinator.acquire(.manualSession, mode: .keepDisplayOn)
        activity.failuresRemaining = 1
        coordinator.release(.manualSession)
        XCTAssertEqual(activity.liveCount, 1, "the stronger display-on activity is kept, not dropped")
        XCTAssertEqual(activity.begun.last?.preventDisplaySleep, true)
        XCTAssertTrue(coordinator.needsReconcile)
        XCTAssertFalse(coordinator.isConsistent)

        // The next change retries and brings the activity into line with the sources.
        try coordinator.acquire(schedule(2), mode: .allowDisplaySleep)
        XCTAssertFalse(coordinator.needsReconcile)
        XCTAssertEqual(activity.liveCount, 1)
        XCTAssertEqual(activity.begun.last?.preventDisplaySleep, false)
        XCTAssertTrue(coordinator.isConsistent)
    }

    // MARK: - Manual session adapter

    func testManualSessionAdapterRegistersAsTheManualSource() throws {
        let adapter = ManualSessionActivity(coordinator: coordinator)
        let token = try adapter.beginActivity(preventDisplaySleep: true, reason: "test")
        XCTAssertEqual(coordinator.activeSources[.manualSession], .keepDisplayOn)
        adapter.endActivity(token)
        XCTAssertNil(coordinator.activeSources[.manualSession])
        XCTAssertEqual(activity.liveCount, 0)
    }
}
